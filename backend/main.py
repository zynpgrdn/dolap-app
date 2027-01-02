import hashlib
import hmac
import math
import os
import re
import secrets
import smtplib
from datetime import date, datetime, timedelta, timezone
from email.message import EmailMessage

import bcrypt
import jwt
from bson import ObjectId
from dotenv import load_dotenv
from fastapi import BackgroundTasks, Depends, FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from typing import Annotated

from bson.errors import InvalidId
from pydantic import BaseModel, EmailStr, Field, StringConstraints, field_validator
from pymongo import MongoClient, ReturnDocument
from pymongo.errors import DuplicateKeyError, PyMongoError
from amounts import convert, recipe_amounts
from courses import COURSE_PAIRS, COURSES
from chatbot import answer_chat
from text_utils import slugify, tr_lower

load_dotenv()
MONGO_URI = os.getenv("MONGO_URI")
DB_NAME = os.getenv("DB_ADI", "dolap_app")
JWT_SECRET = os.getenv("JWT_SECRET")
SMTP_USER = os.getenv("SMTP_USER")
SMTP_PASSWORD = os.getenv("SMTP_PASSWORD")

TOKEN_EXPIRE_DAYS = 30
CODE_EXPIRE_MINUTES = 10
MAX_CODE_ATTEMPTS = 5
RESEND_WAIT_SECONDS = 60

ALLERGENS = {
    "gluten", "lactose", "egg", "fish", "shellfish", "peanut",
    "almond", "hazelnut", "walnut", "sesame", "soy",
}
DIETS = {"none", "vegetarian", "vegan"}

db = MongoClient(MONGO_URI, tz_aware=True)[DB_NAME]
users = db["users"]
users.create_index("email", unique=True)
# Hatalı giriş sayacı (H09). Kayıt yoksa da sayılır, böylece kilitlenme
# "bu e-posta kayıtlı" bilgisini sızdırmaz. 1 gün dokunulmayan kayıt silinir.
login_attempts = db["login_attempts"]
login_attempts.create_index("last_at", expireAfterSeconds=24 * 3600)
products = db["products"]

app = FastAPI(title="DolApp API")


# ---------- Doğrulama hataları (422) Türkçe ve tek cümle (F09) ----------
# Uygulama "detail" metin olunca onu gösteriyor; liste olunca sadece "hata 422" diyordu.

_FIELD_NAMES = {
    "first_name": "Ad", "last_name": "Soyad", "email": "E-posta", "password": "Şifre",
    "code": "Kod", "quantity": "Miktar", "amount": "Miktar", "portion": "Porsiyon",
    "message": "Mesaj", "new_password": "Yeni şifre",
}


def _num(v) -> str:
    return f"{v:g}" if isinstance(v, (int, float)) else str(v)


def _validation_message(err: dict) -> str:
    loc = [str(x) for x in err.get("loc", ()) if x not in ("body", "query", "path")]
    key = loc[-1] if loc else ""
    field = _FIELD_NAMES.get(key, key or "Bilgi")
    kind = err.get("type", "")
    ctx = err.get("ctx") or {}
    if key == "email" and kind in ("value_error", "string_type"):
        return "Geçerli bir e-posta girin."
    if kind == "value_error":           # kendi doğrulayıcılarımızın Türkçe mesajı
        return str(err.get("msg", "")).removeprefix("Value error, ")
    if kind == "string_too_long":
        return f"{field} en fazla {ctx.get('max_length')} karakter olabilir."
    if kind == "string_too_short":
        n = ctx.get("min_length", 1)
        return f"{field} boş olamaz." if n <= 1 else f"{field} en az {n} karakter olmalı."
    if kind == "less_than_equal":
        return f"{field} en fazla {_num(ctx.get('le'))} olabilir."
    if kind in ("greater_than", "greater_than_equal"):
        return f"{field} 0'dan büyük olmalı."
    if kind in ("float_parsing", "int_parsing", "float_type", "int_type"):
        return f"{field} bir sayı olmalı."
    if kind == "missing":
        return f"{field} eksik."
    return f"{field} geçersiz."


@app.exception_handler(RequestValidationError)
async def validation_error_handler(request: Request, exc: RequestValidationError):
    errors = exc.errors()
    message = _validation_message(errors[0]) if errors else "Bilgileri kontrol edin."
    return JSONResponse(status_code=422, content={"detail": message})
bearer = HTTPBearer()
optional_bearer = HTTPBearer(auto_error=False)  # token varsa okunur, yoksa hata vermez


# ---------- İstek modelleri ----------

# bcrypt en fazla 72 BAYT alır. ş, ğ, ü gibi harfler UTF-8'de 2 bayt olduğu için
# 64 karakterlik Türkçe bir şifre sınırı aşabilir (H05). Uygulamadaki
# validators.dart aynı kuralı kullanır.
MAX_PASSWORD_BYTES = 72
PASSWORD_TOO_LONG = ("Şifre çok uzun. Daha kısa bir şifre seç "
                     "(ş, ğ, ü gibi harfler iki karakter sayılır).")


# Baştaki/sondaki boşluklar silinir, sonra uzunluğa bakılır: "   " -> "Ad boş olamaz." (H07)
# Şifreye uygulanmaz, şifredeki boşluklar şifrenin parçasıdır.
Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=50)]


def check_password_bytes(v: str) -> str:
    if len(v.encode("utf-8")) > MAX_PASSWORD_BYTES:
        raise ValueError(PASSWORD_TOO_LONG)
    return v


class RegisterRequest(BaseModel):
    first_name: Name
    last_name: Name
    email: EmailStr
    password: str = Field(min_length=6, max_length=64)

    @field_validator("password")
    @classmethod
    def password_fits_bcrypt(cls, v: str) -> str:
        return check_password_bytes(v)


class LoginRequest(BaseModel):
    email: EmailStr
    password: str


class VerifyRequest(BaseModel):
    code: str = Field(min_length=6, max_length=6)


class ForgotPasswordRequest(BaseModel):
    email: EmailStr


class ResetPasswordRequest(BaseModel):
    email: EmailStr
    code: str = Field(min_length=6, max_length=6)
    new_password: str = Field(min_length=6, max_length=64)

    @field_validator("new_password")
    @classmethod
    def password_fits_bcrypt(cls, v: str) -> str:
        return check_password_bytes(v)


class PreferencesRequest(BaseModel):
    allergens: list[str] = []
    diet: str = "none"


# ---------- Yardımcılar ----------

def create_token(user_id: str) -> str:
    expires = datetime.now(timezone.utc) + timedelta(days=TOKEN_EXPIRE_DAYS)
    return jwt.encode({"sub": user_id, "exp": expires}, JWT_SECRET, algorithm="HS256")


def user_to_json(u: dict) -> dict:
    return {
        "id": str(u["_id"]),
        "first_name": u["first_name"],
        "last_name": u["last_name"],
        "email": u["email"],
        "email_verified": u.get("email_verified", False),
        "allergens": u.get("allergens", []),
        "diet": u.get("diet"),
        "preferences_completed": u.get("preferences_completed", False),
    }


def current_user(credentials: HTTPAuthorizationCredentials = Depends(bearer)) -> dict:
    # 1) Token: bozuk, süresi dolmuş ya da içi yanlışsa 401 (uygulama oturumu siler)
    try:
        payload = jwt.decode(credentials.credentials, JWT_SECRET, algorithms=["HS256"])
        user_id = ObjectId(payload["sub"])
    except (jwt.PyJWTError, InvalidId, KeyError, TypeError):
        raise HTTPException(status_code=401, detail="Oturum geçersiz veya süresi dolmuş.")
    # 2) Veritabanı: geçici kopukluk oturumu bozmaz, 503 döner (H10)
    try:
        user = users.find_one({"_id": user_id})
    except PyMongoError:
        raise HTTPException(status_code=503, detail="Şu an sunucuya ulaşılamıyor, birazdan tekrar dene.")
    if not user:
        raise HTTPException(status_code=401, detail="Kullanıcı bulunamadı.")
    return user




def verified_user(user: dict = Depends(current_user)) -> dict:
    """E-postasını doğrulamış kullanıcı (H08). Doğrulamamışsa 403: uygulama zaten kod
    ekranında tutuyor, bu kontrol aynı kuralı sunucuda da uygular (Swagger, başka istemci)."""
    if not user.get("email_verified"):
        raise HTTPException(status_code=403, detail="Önce e-posta adresini doğrulamalısın.")
    return user

def optional_user(credentials: HTTPAuthorizationCredentials | None = Depends(optional_bearer)) -> dict | None:
    """Giriş yapılmışsa kullanıcıyı, yapılmamışsa ya da token geçersizse None döndürür."""
    if credentials is None:
        return None
    try:
        return current_user(credentials)
    except HTTPException:
        return None


def hash_code(code: str) -> str:
    return hmac.new(JWT_SECRET.encode(), code.encode(), hashlib.sha256).hexdigest()


def new_verification() -> tuple[str, dict]:
    code = f"{secrets.randbelow(1_000_000):06d}"
    now = datetime.now(timezone.utc)
    return code, {
        "code_hash": hash_code(code),
        "expires_at": now + timedelta(minutes=CODE_EXPIRE_MINUTES),
        "attempts": 0,
        "last_sent_at": now,
    }


def send_code_email(to: str, first_name: str, code: str, *, subject: str,
                    purpose: str, dev_label: str) -> None:
    if not SMTP_USER or not SMTP_PASSWORD:
        print(f"[GELİŞTİRME] {to} için {dev_label}: {code}")
        return
    msg = EmailMessage()
    msg["Subject"] = subject
    msg["From"] = f"DolApp <{SMTP_USER}>"
    msg["To"] = to
    msg.set_content(
        f"Merhaba {first_name},\n\n"
        f"{purpose} kodun: {code}\n\n"
        f"Kod {CODE_EXPIRE_MINUTES} dakika geçerlidir.\n"
        "Bu isteği sen yapmadıysan bu e-postayı yok sayabilirsin."
    )
    try:
        with smtplib.SMTP_SSL("smtp.gmail.com", 465) as smtp:
            smtp.login(SMTP_USER, SMTP_PASSWORD)
            smtp.send_message(msg)
    except Exception as e:
        print(f"[HATA] {subject} e-postası gönderilemedi ({to}): {e}")


def send_verification_email(to: str, first_name: str, code: str) -> None:
    send_code_email(to, first_name, code,
                    subject="DolApp - E-posta doğrulama kodun",
                    purpose="DolApp hesabını doğrulamak için",
                    dev_label="doğrulama kodu")


def send_reset_email(to: str, first_name: str, code: str) -> None:
    send_code_email(to, first_name, code,
                    subject="DolApp - Şifre sıfırlama kodun",
                    purpose="DolApp şifreni sıfırlamak için",
                    dev_label="şifre sıfırlama kodu")


# ---------- Uç noktalar ----------

@app.get("/")
def health():
    return {"status": "ok"}


@app.post("/register", status_code=201)
def register(body: RegisterRequest, background: BackgroundTasks):
    email = body.email.lower()
    if users.find_one({"email": email}):
        raise HTTPException(status_code=409, detail="Bu e-posta ile kayıtlı bir hesap zaten var.")
    code, verification = new_verification()
    user = {
        "first_name": body.first_name.strip(),
        "last_name": body.last_name.strip(),
        "email": email,
        "password_hash": bcrypt.hashpw(body.password.encode(), bcrypt.gensalt()).decode(),
        "email_verified": False,
        "verification": verification,
        "allergens": [],
        "diet": None,
        "preferences_completed": False,
        "created_at": datetime.now(timezone.utc),
    }
    try:
        result = users.insert_one(user)
    except DuplicateKeyError:
        # Aynı e-postayla iki istek tam aynı anda geldiyse ikincisi buraya düşer (H11)
        raise HTTPException(status_code=409, detail="Bu e-posta ile kayıtlı bir hesap zaten var.")
    user["_id"] = result.inserted_id
    background.add_task(send_verification_email, email, user["first_name"], code)
    return {"token": create_token(str(result.inserted_id)), "user": user_to_json(user)}


# ---------- Hatalı giriş sınırı (H09) ----------
MAX_LOGIN_FAILS = 5        # bu kadar yanlış şifreden sonra...
LOGIN_LOCK_MINUTES = 5     # ...e-posta bu kadar dakika kilitlenir


def _utc(dt: datetime) -> datetime:
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


def check_login_lock(email: str) -> None:
    """Kilitliyse 429: "Çok fazla hatalı deneme. 4 dakika sonra tekrar dene." """
    doc = login_attempts.find_one({"_id": email})
    locked_until = doc and doc.get("locked_until")
    if not locked_until:
        return
    left = (_utc(locked_until) - datetime.now(timezone.utc)).total_seconds()
    if left > 0:
        minutes = max(1, math.ceil(left / 60))
        raise HTTPException(status_code=429,
                            detail=f"Çok fazla hatalı deneme. {minutes} dakika sonra tekrar dene.")


def record_login_fail(email: str) -> None:
    """Hatayı sayar; sınıra ulaşıldıysa kilitler ve hemen 429 döner."""
    now = datetime.now(timezone.utc)
    doc = login_attempts.find_one_and_update(
        {"_id": email},
        {"$inc": {"fails": 1}, "$set": {"last_at": now}},
        upsert=True, return_document=ReturnDocument.AFTER,
    )
    if doc["fails"] >= MAX_LOGIN_FAILS:
        login_attempts.update_one({"_id": email}, {"$set": {
            "fails": 0, "locked_until": now + timedelta(minutes=LOGIN_LOCK_MINUTES)}})
        raise HTTPException(status_code=429, detail=(
            f"Çok fazla hatalı deneme. {LOGIN_LOCK_MINUTES} dakika sonra tekrar dene."))


def clear_login_fails(email: str) -> None:
    login_attempts.delete_one({"_id": email})


@app.post("/login")
def login(body: LoginRequest):
    email = body.email.lower()
    check_login_lock(email)      # kilitliyken doğru şifre de kabul edilmez
    # 72 bayttan uzun şifre hiçbir hesabın şifresi olamaz; bcrypt'e sormadan
    # aynı mesajı dön, yoksa bcrypt hata verip sunucu 500 dönüyordu (H06).
    too_long = len(body.password.encode("utf-8")) > MAX_PASSWORD_BYTES
    user = None if too_long else users.find_one({"email": email})
    if not user or not bcrypt.checkpw(body.password.encode(), user["password_hash"].encode()):
        record_login_fail(email)
        raise HTTPException(status_code=401, detail="E-posta veya şifre hatalı.")
    clear_login_fails(email)
    return {"token": create_token(str(user["_id"])), "user": user_to_json(user)}


# ---------- Şifremi unuttum (E01) ----------
# E-posta doğrulamadaki kod sistemi (new_verification, hash_code) aynen kullanılır.
# Kod kullanıcının "password_reset" alanında tutulur.

FORGOT_MESSAGE = "Bu e-posta kayıtlıysa şifre sıfırlama kodu gönderildi."


@app.post("/forgot-password")
def forgot_password(body: ForgotPasswordRequest, background: BackgroundTasks):
    """Kayıtlı olsun olmasın aynı cevap: hangi e-postanın kayıtlı olduğu buradan anlaşılmaz."""
    user = users.find_one({"email": body.email.lower()})
    if user:
        r = user.get("password_reset")
        too_soon = r and (datetime.now(timezone.utc) - _utc(r["last_sent_at"])
                          ).total_seconds() < RESEND_WAIT_SECONDS
        if not too_soon:     # 60 saniyede bir kod gönderilir (uygulama da geri sayar)
            code, reset = new_verification()
            users.update_one({"_id": user["_id"]}, {"$set": {"password_reset": reset}})
            background.add_task(send_reset_email, user["email"], user["first_name"], code)
    return {"message": FORGOT_MESSAGE}


@app.post("/reset-password")
def reset_password(body: ResetPasswordRequest):
    email = body.email.lower()
    user = users.find_one({"email": email})
    r = user.get("password_reset") if user else None
    if not r:
        raise HTTPException(status_code=400, detail="Kod hatalı ya da süresi dolmuş. Yeni kod iste.")
    if r["attempts"] >= MAX_CODE_ATTEMPTS:
        raise HTTPException(status_code=429, detail="Çok fazla hatalı deneme. Yeni kod iste.")
    if datetime.now(timezone.utc) > _utc(r["expires_at"]):
        raise HTTPException(status_code=400, detail="Kodun süresi doldu. Yeni kod iste.")
    if not hmac.compare_digest(hash_code(body.code), r["code_hash"]):
        users.update_one({"_id": user["_id"]}, {"$inc": {"password_reset.attempts": 1}})
        left = MAX_CODE_ATTEMPTS - r["attempts"] - 1
        raise HTTPException(status_code=400, detail=f"Kod hatalı. Kalan deneme hakkı: {left}")
    users.update_one({"_id": user["_id"]}, {
        "$set": {
            "password_hash": bcrypt.hashpw(body.new_password.encode(), bcrypt.gensalt()).decode(),
            # Kodu e-postasından aldığı için adresin ona ait olduğu da kanıtlandı
            "email_verified": True,
        },
        "$unset": {"password_reset": "", "verification": ""},
    })
    clear_login_fails(email)     # H09 kilidi varsa kalksın
    user = users.find_one({"_id": user["_id"]})
    return {"token": create_token(str(user["_id"])), "user": user_to_json(user)}


@app.get("/me")
def me(user: dict = Depends(current_user)):
    return user_to_json(user)


@app.post("/verify-email")
def verify_email(body: VerifyRequest, user: dict = Depends(current_user)):
    if user.get("email_verified"):
        return user_to_json(user)
    v = user.get("verification")
    if not v:
        raise HTTPException(status_code=400, detail="Doğrulama kodu bulunamadı. Yeni kod iste.")
    if v["attempts"] >= MAX_CODE_ATTEMPTS:
        raise HTTPException(status_code=429, detail="Çok fazla hatalı deneme. Yeni kod iste.")
    if datetime.now(timezone.utc) > v["expires_at"]:
        raise HTTPException(status_code=400, detail="Kodun süresi doldu. Yeni kod iste.")
    if not hmac.compare_digest(hash_code(body.code), v["code_hash"]):
        users.update_one({"_id": user["_id"]}, {"$inc": {"verification.attempts": 1}})
        left = MAX_CODE_ATTEMPTS - v["attempts"] - 1
        raise HTTPException(status_code=400, detail=f"Kod hatalı. Kalan deneme hakkı: {left}")
    users.update_one(
        {"_id": user["_id"]},
        {"$set": {"email_verified": True}, "$unset": {"verification": ""}},
    )
    return user_to_json(users.find_one({"_id": user["_id"]}))


@app.post("/resend-code")
def resend_code(background: BackgroundTasks, user: dict = Depends(current_user)):
    if user.get("email_verified"):
        raise HTTPException(status_code=400, detail="E-posta adresin zaten doğrulanmış.")
    v = user.get("verification")
    if v:
        passed = (datetime.now(timezone.utc) - v["last_sent_at"]).total_seconds()
        if passed < RESEND_WAIT_SECONDS:
            wait = int(RESEND_WAIT_SECONDS - passed) + 1
            raise HTTPException(status_code=429, detail=f"Yeni kod için {wait} saniye bekle.")
    code, verification = new_verification()
    users.update_one({"_id": user["_id"]}, {"$set": {"verification": verification}})
    background.add_task(send_verification_email, user["email"], user["first_name"], code)
    return {"message": "Yeni kod gönderildi."}


@app.put("/me/preferences")
def update_preferences(body: PreferencesRequest, user: dict = Depends(current_user)):
    if not user.get("email_verified"):
        raise HTTPException(status_code=403, detail="Önce e-posta adresini doğrulamalısın.")
    unknown = set(body.allergens) - ALLERGENS
    if unknown:
        raise HTTPException(status_code=400, detail=f"Bilinmeyen alerjen: {', '.join(sorted(unknown))}")
    if body.diet not in DIETS:
        raise HTTPException(status_code=400, detail="Geçersiz beslenme tercihi.")
    users.update_one(
        {"_id": user["_id"]},
        {"$set": {
            "allergens": sorted(set(body.allergens)),
            "diet": body.diet,
            "preferences_completed": True,
        }},
    )
    return user_to_json(users.find_one({"_id": user["_id"]}))


class DeleteAccountRequest(BaseModel):
    password: str


@app.post("/me/delete")
def delete_account(body: DeleteAccountRequest, user: dict = Depends(current_user)):
    """Hesabı, dolabındaki bütün ürünleri ve günün menülerini kalıcı olarak siler (E02). Şifre tekrar sorulur."""
    password = body.password.encode()
    if len(password) > MAX_PASSWORD_BYTES or not bcrypt.checkpw(password, user["password_hash"].encode()):
        # 401 değil 400: 401 uygulamada "oturum bitti" anlamına gelir
        raise HTTPException(status_code=400, detail="Şifre hatalı.")
    pantry.delete_many({"user_id": user["_id"]})
    daily_menus.delete_many({"user_id": user["_id"]})   # U21
    users.delete_one({"_id": user["_id"]})
    clear_login_fails(user["email"])
    return {"message": "Hesabın silindi."}


@app.get("/catalog")
def catalog():
    docs = list(products.find({}, {"search_terms": 0}))
    categories = sorted(
        (d for d in docs if d["parent"] is None and not d.get("hidden")),
        key=lambda d: d.get("order", 99),
    )
    items = [d for d in docs if d["selectable"] and not d["always_available"]]
    return {
        "categories": [
            {"id": c["_id"], "name": c["name"], "emoji": c.get("emoji", "")} for c in categories
        ],
        "products": [
            {
                "id": p["_id"],
                "name": p["name"],
                "category": p["category"],
                "group": p["group"],
                "storage": p["storage"],
                "shelf_life_days": p["shelf_life_days"],
                # false: nadir ürün; kategori sayfasında gösterilmez, sadece aramada çıkar
                "featured": p.get("featured", True),
            }
            for p in items
        ],
    }

# ---------- Dolap ----------

pantry = db["pantry"]
pantry.create_index([("user_id", 1), ("expires_at", 1)])

TR_TZ = timezone(timedelta(hours=3))   # Türkiye saati
EXPIRING_SOON_DAYS = 2                  # bu kadar gün veya daha az kaldıysa uyarı
FREEZABLE_CATEGORIES = {"meat", "seafood"}   # dondurucuya konabilen kategoriler
FROZEN_SHELF_LIFE_DAYS = 90                  # dondurucuda kaç gün dayanır

# Miktar birimleri (#4 kararı: miktar elle girilir, kullanınca elle düşülür)
UNITS = {"adet": "adet", "paket": "paket", "g": "g", "kg": "kg", "ml": "ml", "l": "L"}


class PantryAddRequest(BaseModel):
    product_id: str
    purchased_at: date | None = None    # boş bırakılırsa bugün
    opened: bool = False                # paketli ürün zaten açıksa True
    frozen: bool = False                # et/balık dondurucuya konduysa True
    quantity: float = Field(default=1, gt=0, le=100000)   # ne kadar alındı
    unit: str = "adet"                  # UNITS'ten biri


class PantryUseRequest(BaseModel):
    amount: float = Field(gt=0, le=100000)   # ne kadar kullanıldı (ürünün kendi biriminde)


class PantryQuantityRequest(BaseModel):
    quantity: float = Field(gt=0, le=100000)  # elde kalan miktar
    unit: str


# Birime göre en fazla miktar (F09). Uygulamadaki pantry_api.dart → kMaxAmount ile aynı.
MAX_QUANTITY = {"adet": 500, "paket": 500, "g": 50000, "kg": 50, "ml": 50000, "l": 50}


def check_unit(unit: str) -> str:
    if unit not in UNITS:
        raise HTTPException(status_code=400, detail="Geçersiz birim. Seçenekler: " + ", ".join(UNITS.values()))
    return unit


def check_quantity(quantity: float, unit: str) -> None:
    """Ör. 800 adet ya da 60 kg: "En fazla 500 adet girebilirsin." (422)"""
    limit = MAX_QUANTITY.get(unit)
    if limit is not None and quantity > limit:
        raise HTTPException(status_code=422,
                            detail=f"En fazla {limit:g} {UNITS[unit]} girebilirsin.")


def quantity_text(quantity: float, unit: str) -> str:
    """Ekranda görünen metin: (1.5, "kg") -> "1,5 kg", (6, "adet") -> "6 adet"."""
    number = f"{quantity:.2f}".rstrip("0").rstrip(".").replace(".", ",")
    return f"{number} {UNITS.get(unit, unit)}"


def today() -> date:
    return datetime.now(TR_TZ).date()


def to_dt(d: date) -> datetime:
    return datetime(d.year, d.month, d.day, tzinfo=timezone.utc)


def pantry_item_to_json(item: dict, product: dict | None) -> dict:
    expires = item.get("expires_at")
    days_left = (expires.date() - today()).days if expires else None
    return {
        "id": str(item["_id"]),
        "product_id": item["product_id"],
        "name": product["name"] if product else item["product_id"],
        "category": product["category"] if product else None,
        "storage": item["storage"],
        "purchased_at": item["purchased_at"].date().isoformat(),
        "opened": item["opened"],
        "frozen": item.get("frozen", False),
        "opened_at": item["opened_at"].date().isoformat() if item.get("opened_at") else None,
        "expires_at": expires.date().isoformat() if expires else None,
        "days_left": days_left,
        "expired": days_left is not None and days_left < 0,
        "expiring_soon": days_left is not None and 0 <= days_left <= EXPIRING_SOON_DAYS,
        # Miktar alanı yokken eklenmiş eski kayıtlar "1 adet" sayılır
        "quantity": item.get("quantity", 1),
        "unit": item.get("unit", "adet"),
        "quantity_text": quantity_text(item.get("quantity", 1), item.get("unit", "adet")),
        # Biten ürünler silinmez, Dolabım'ın altında "Bitenler"de görünür (#17)
        "finished": item.get("finished", False),
        "finished_at": item["finished_at"].date().isoformat() if item.get("finished_at") else None,
    }


def user_pantry(user: dict, include_finished: bool = False) -> list[dict]:
    """Kullanıcının dolabı. Bitenler (finished) varsayılan olarak dahil değil: öneriler,
    SKT uyarıları ve "Yaptım" sadece elde olanlara bakar."""
    query = {"user_id": user["_id"]}
    if not include_finished:
        query["finished"] = {"$ne": True}
    items = list(pantry.find(query))
    prods = {p["_id"]: p for p in products.find({"_id": {"$in": [i["product_id"] for i in items]}})}
    result = [pantry_item_to_json(i, prods.get(i["product_id"])) for i in items]
    # SKT'si en yakın olan en üstte, SKT'si başlamamış (açılmamış paketli) olanlar en altta
    # Bitenler en altta
    result.sort(key=lambda x: (x["finished"], x["days_left"] is None, x["days_left"] or 0, x["name"]))
    return result


def mark_finished(item: dict) -> None:
    pantry.update_one({"_id": item["_id"]}, {"$set": {
        "quantity": 0, "finished": True, "finished_at": datetime.now(timezone.utc)}})


# Kullanınca paketi "açılmış" saydığımız birimler (H23). Adet/paket kayıtlarında
# biri açılınca hepsi açılmış sayılmaz, onlara dokunulmaz.
OPEN_ON_USE_UNITS = {"g", "kg", "ml", "l"}


def open_fields(product: dict | None) -> dict:
    """Paketi bugün açılmış say: SKT bugünden itibaren ürünün raf ömrü kadar."""
    days = product["shelf_life_days"] if product else 7
    return {
        "opened": True,
        "opened_at": to_dt(today()),
        "expires_at": to_dt(today() + timedelta(days=days)),
    }


def opens_on_use(item: dict) -> bool:
    """Bir kısmı kullanılan kapalı paket (g, kg, ml, L; dondurucuda değil) açılmış sayılır (H23)."""
    return (item.get("storage") == "packaged" and not item.get("opened")
            and not item.get("frozen") and item.get("unit") in OPEN_ON_USE_UNITS)


def find_own_item(item_id: str, user: dict) -> dict:
    try:
        item = pantry.find_one({"_id": ObjectId(item_id), "user_id": user["_id"]})
    except Exception:
        item = None
    if not item:
        raise HTTPException(status_code=404, detail="Ürün dolabında bulunamadı.")
    return item


@app.get("/pantry")
def get_pantry(user: dict = Depends(verified_user)):
    """Elde olanlar ve en altta bitenler ("finished": true)."""
    return user_pantry(user, include_finished=True)


@app.post("/pantry", status_code=201)
def add_to_pantry(body: PantryAddRequest, user: dict = Depends(verified_user)):
    product = products.find_one({"_id": body.product_id, "selectable": True})
    if not product or product.get("always_available"):
        raise HTTPException(status_code=404, detail="Ürün katalogda bulunamadı.")
    purchased = body.purchased_at or today()
    if purchased > today():
        raise HTTPException(status_code=400, detail="Alış tarihi ileri bir tarih olamaz.")

    unit = check_unit(body.unit)
    check_quantity(body.quantity, unit)
    frozen = body.frozen
    if frozen and product["category"] not in FREEZABLE_CATEGORIES:
        raise HTTPException(status_code=400, detail="Bu ürün dondurucuya eklenemez.")
    days = FROZEN_SHELF_LIFE_DAYS if frozen else product["shelf_life_days"]
    item = {
        "user_id": user["_id"],
        "product_id": product["_id"],
        "storage": product["storage"],
        "purchased_at": to_dt(purchased),
        "opened": False,
        "opened_at": None,
        "frozen": frozen,
        "expires_at": None,
        "quantity": body.quantity,
        "unit": unit,
        "added_at": datetime.now(timezone.utc),
    }
    if product["storage"] == "fresh":
        # Taze ürün: SKT alış tarihinden başlar
        item["expires_at"] = to_dt(purchased + timedelta(days=days))
    elif body.opened:
        # Paketli ama zaten açık: SKT bugünden başlar
        item["opened"] = True
        item["opened_at"] = to_dt(today())
        item["expires_at"] = to_dt(today() + timedelta(days=days))

    # Aynı ürün "Bitenler"de duruyorsa yeniden alınmış demektir: eski kaydı kaldır
    pantry.delete_many({"user_id": user["_id"], "product_id": product["_id"], "finished": True})
    result = pantry.insert_one(item)
    item["_id"] = result.inserted_id
    return pantry_item_to_json(item, product)


@app.post("/pantry/{item_id}/open")
def open_item(item_id: str, user: dict = Depends(verified_user)):
    item = find_own_item(item_id, user)
    if item["storage"] != "packaged":
        raise HTTPException(status_code=400, detail="Taze ürünlerde 'Açıldı' kullanılmaz.")
    if item["opened"]:
        raise HTTPException(status_code=400, detail="Bu ürün zaten açılmış.")
    product = products.find_one({"_id": item["product_id"]})
    update = open_fields(product)
    pantry.update_one({"_id": item["_id"]}, {"$set": update})
    item.update(update)
    return pantry_item_to_json(item, product)


@app.post("/pantry/{item_id}/thaw")
def thaw_item(item_id: str, user: dict = Depends(verified_user)):
    item = find_own_item(item_id, user)
    if not item.get("frozen"):
        raise HTTPException(status_code=400, detail="Bu ürün dondurucuda değil.")
    product = products.find_one({"_id": item["product_id"]})
    days = product["shelf_life_days"] if product else 2
    update = {"frozen": False, "expires_at": to_dt(today() + timedelta(days=days))}
    pantry.update_one({"_id": item["_id"]}, {"$set": update})
    item.update(update)
    return pantry_item_to_json(item, product)


@app.post("/pantry/{item_id}/use")
def use_item(item_id: str, body: PantryUseRequest, user: dict = Depends(verified_user)):
    """Kullanılan miktarı düşer. Hepsi kullanıldıysa ürün "Bitenler"e geçer ("finished": true)."""
    item = find_own_item(item_id, user)
    remaining = round(item.get("quantity", 1) - body.amount, 3)
    if remaining <= 0:
        mark_finished(item)
        item.update(quantity=0, finished=True, finished_at=datetime.now(timezone.utc))
    else:
        update = {"quantity": remaining}
        if opens_on_use(item):
            update |= open_fields(products.find_one({"_id": item["product_id"]}))
        pantry.update_one({"_id": item["_id"]}, {"$set": update})
        item.update(update)
    product = products.find_one({"_id": item["product_id"]})
    return {"finished": remaining <= 0, "item": pantry_item_to_json(item, product)}


@app.put("/pantry/{item_id}/quantity")
def set_quantity(item_id: str, body: PantryQuantityRequest, user: dict = Depends(verified_user)):
    """Elde kalan miktarı düzeltir (ör. "1 kg aldım, yarısı kaldı" -> 500 g)."""
    item = find_own_item(item_id, user)
    unit = check_unit(body.unit)
    check_quantity(body.quantity, unit)
    update = {"quantity": body.quantity, "unit": unit, "finished": False, "finished_at": None}
    pantry.update_one({"_id": item["_id"]}, {"$set": update})
    item.update(update)
    product = products.find_one({"_id": item["product_id"]})
    return pantry_item_to_json(item, product)


@app.delete("/pantry/{item_id}", status_code=204)
def delete_item(item_id: str, user: dict = Depends(verified_user)):
    item = find_own_item(item_id, user)
    pantry.delete_one({"_id": item["_id"]})


@app.get("/alerts")
def alerts(user: dict = Depends(verified_user)):
    items = user_pantry(user)
    return {
        "expired": [i for i in items if i["expired"]],
        "expiring_soon": [i for i in items if i["expiring_soon"]],
    }


# ---------- Tarifler ----------

recipes = db["recipes"]
recipes.create_index([("title", 1), ("_id", 1)])  # E06: sayfalamada kararlı sıra
RECIPES_PAGE_SIZE = 20


# Aramada aynı sayılan harfler: "yogurt" da "yoğurt"u bulur
_TR_GROUPS = ["iıİI", "cçCÇ", "gğGĞ", "oöOÖ", "sşSŞ", "uüUÜ"]


def _search_regex(q: str) -> str:
    """Türkçe harf farkını (ı/i, ğ/g, ş/s, ç/c, ö/o, ü/u) yok sayan arama deseni.
    Büyük-küçük harf duyarsızlığı sorguda $options: "i" ile verilir."""
    out = []
    for ch in q.strip():
        group = next((g for g in _TR_GROUPS if ch in g), None)
        out.append(f"[{group}]" if group else re.escape(ch))
    return "".join(out)


def recipe_summary(r: dict) -> dict:
    return {
        "id": r["_id"],
        "title": r["title"],
        "image": r.get("image"),
        "category": r.get("category"), "course": r.get("course"),
    }


@app.get("/recipes")
def list_recipes(
    q: str = "",
    page: int = 1,
    limit: int = RECIPES_PAGE_SIZE,
    course: str | None = None,
    owned: bool = False,
    user: dict | None = Depends(optional_user),
):
    """Tarif listesi. U19: course=soup gibi türe göre süzer; owned=true ise sadece
    dolaptakilerle (ve her zaman evde olanlarla) yapılabilenler gelir, giriş gerekir.
    Giriş yapılmışsa her tarifin eksikleri de gelir: missing [{id, name}], bilinmiyorsa null."""
    page = max(page, 1)
    limit = min(max(limit, 1), 50)
    query = {"title": {"$regex": _search_regex(q), "$options": "i"}} if q.strip() else {}
    query["allergens"] = {"$exists": True}   # alerjen bilgisi henüz hesaplanmamış tarifler gösterilmez

    if course:
        if course not in COURSES:
            raise HTTPException(status_code=400, detail="Bilinmeyen tarif türü.")
        query["course"] = course

    # Giriş yapılmış ve doğrulanmışsa dolaptakiler (üst grupları dahil) + her zaman evde olanlar
    have: set | None = None
    if user and user.get("email_verified"):
        always = {p["_id"] for p in products.find({"always_available": True}, {"_id": 1})}
        have = set(_owned(user, _parents())) | always

    if owned:
        if have is None:
            raise HTTPException(status_code=401, detail="Dolabındakileri görmek için giriş yapmalısın.")
        query["fully_matched"] = True
        if not course:
            query["course"] = {"$ne": "basics"}   # salça, sos gibi hazırlıklar bu listede çıkmasın
        # Tarifin hiçbir zorunlu ürünü "elimde olanlar"ın dışında olmasın
        query["$and"] = [
            {"product_ids": {"$not": {"$elemMatch": {"$nin": sorted(have)}}}},
            {"product_ids.0": {"$exists": True}},
        ]

    total = recipes.count_documents(query)
    docs = list(
        recipes.find(query, {"title": 1, "image": 1, "category": 1, "course": 1,
                             "product_ids": 1, "fully_matched": 1})
        .sort([("title", 1), ("_id", 1)])
        .skip((page - 1) * limit)
        .limit(limit)
    )

    items = [recipe_summary(r) for r in docs]
    if have is not None:
        missing_of = {
            r["_id"]: list(dict.fromkeys(p for p in r.get("product_ids", []) if p not in have))
            for r in docs if r.get("fully_matched")
        }
        names = {
            p["_id"]: p["name"]
            for p in products.find({"_id": {"$in": [m for ms in missing_of.values() for m in ms]}}, {"name": 1})
        }
        for item in items:
            ms = missing_of.get(item["id"])
            # Eşleşmesi eksik tarifte neyin eksik olduğunu bilemeyiz: null
            item["missing"] = None if ms is None else [{"id": m, "name": names.get(m, m)} for m in ms]

    return {
        "items": items,
        "page": page,
        "total": total,
        "has_more": page * limit < total,
    }


ALLERGEN_NAMES = {
    "gluten": "gluten", "lactose": "laktoz (süt)", "egg": "yumurta", "fish": "balık",
    "shellfish": "kabuklu deniz ürünü", "peanut": "yer fıstığı", "almond": "badem",
    "hazelnut": "fındık", "walnut": "ceviz", "sesame": "susam", "soy": "soya",
}


def recipe_warnings(r: dict, user: dict | None, found: dict) -> list[str]:
    """Tarif kullanıcının alerjenlerine ya da diyetine uymuyorsa uyarı metinleri.

    Tarif yine gösterilir (Tarifler listesi göz atmak için); sadece detayda uyarılır.
    """
    if not user:
        return []
    user_allergens = set(user.get("allergens") or [])
    diet = user.get("diet") or "none"
    if "allergens" not in r:
        return ["Bu tarifin alerjen bilgisi henüz hesaplanmadı, malzemeleri kendin kontrol et."] \
            if user_allergens or diet != "none" else []

    def names(pred) -> str:
        hits = sorted({p["name"] for p in found.values() if pred(p)})
        return f" ({', '.join(hits)})" if hits else ""

    warnings = []
    for a in sorted(user_allergens & set(r.get("allergens", []))):
        warnings.append(f"{ALLERGEN_NAMES.get(a, a).capitalize()} içeriyor"
                        + names(lambda p, a=a: a in p.get("allergens", [])))
    if diet == "vegan" and r.get("diet") != "vegan":
        warnings.append("Vegan değil: hayvansal ürün içeriyor"
                        + names(lambda p: bool(p.get("animal"))))
    elif diet == "vegetarian" and r.get("diet") == "none":
        warnings.append("Vejetaryen değil: et veya balık içeriyor"
                        + names(lambda p: bool({"meat", "fish"} & set(p.get("animal", [])))))
    return warnings


@app.get("/recipes/{recipe_id}")
def get_recipe(recipe_id: str, user: dict | None = Depends(optional_user)):
    r = recipes.find_one({"_id": recipe_id})
    if not r:
        raise HTTPException(status_code=404, detail="Tarif bulunamadı.")
    # Giriş yapılmışsa dolaptakiler (üst grupları dahil, #11'deki kurallarla)
    owned = _owned(user, _parents()) if user else {}
    ids = r.get("product_ids")
    if ids is None:  # build_products.py henüz bu alanı yazmadıysa
        ids = [slugify(n) for n in r.get("ingredient_names", [])]
    # Aynı ürün iki satırda geçse bile bir kez gösterilir ("tavuk" + "tavuk eti")
    ids = list(dict.fromkeys(ids))
    optional_ids = [i for i in dict.fromkeys(r.get("optional_product_ids", [])) if i not in ids]
    found = {p["_id"]: p for p in products.find({"_id": {"$in": ids + optional_ids}})}
    matched = []
    for pid in ids + optional_ids:
        p = found.get(pid)
        if p:
            matched.append({
                # true: isteğe bağlı ("üzeri için ceviz"); dolapta olmasa da tarif yapılabilir
                "optional": pid in optional_ids and pid not in ids,
                "id": p["_id"],
                "name": p["name"],
                "always_available": p.get("always_available", False),
                # true: genel ad ("tavuk"); bu kategorideki herhangi bir ürün karşılar
                "is_group": not p.get("selectable", True),
                                # true: dolapta var (genel adlarda o gruptan herhangi bir ürün yeter)
                "in_pantry": p.get("always_available", False) or pid in owned,
            })
    return {
        **recipe_summary(r),
        "servings": r.get("servings"),
        "source_url": r.get("url"),
        "ingredients": r.get("raw_ingredients", []),
        "products": matched,
        "instructions": r.get("instructions", []),
        # Kullanıcının alerjenine/diyetine uymuyorsa detayda gösterilecek uyarılar
        "warnings": recipe_warnings(r, user, found),
    }

# ---------- Öneri motoru (#11) ----------

# Kullanıcının diyetine göre yiyebileceği tarif diyetleri (DATA.md → recipes.diet)
DIET_OK = {
    "vegan": ["vegan"],
    "vegetarian": ["vegan", "vegetarian"],
    "none": ["vegan", "vegetarian", "none"],
}
RECOMMEND_LIMIT = 30
NO_EXPIRY = 10_000  # SKT'si başlamamış (açılmamış) ürünler sıralamada en sona


def _parents() -> dict:
    """Ürün/grup id'si -> bir üstünün id'si (kategorilerde None)."""
    return {p["_id"]: p.get("parent") for p in products.find({}, {"parent": 1})}


def _with_ancestors(pid: str, parents: dict) -> list[str]:
    """Ürün + üstleri: kasar-peyniri -> [kasar-peyniri, cheese, dairy].
    Sadece yukarı çıkar; kardeş alt türler (beyaz peynir) eklenmez."""
    chain = []
    while pid and pid not in chain:  # yanlış veride sonsuz döngüye girmesin
        chain.append(pid)
        pid = parents.get(pid)
    return chain


def _owned(user: dict, parents: dict) -> dict[str, int]:
    """Kullanıcının elindekiler: id -> SKT'ye kalan gün (en yakını).
    Dolaptaki ürünlerin üst grupları da eklenir. Süresi geçmiş ürünler sayılmaz."""
    owned: dict[str, int] = {}
    for item in user_pantry(user):
        if item["expired"]:
            continue
        days = item["days_left"] if item["days_left"] is not None else NO_EXPIRY
        for pid in _with_ancestors(item["product_id"], parents):
            owned[pid] = min(days, owned.get(pid, NO_EXPIRY))
    return owned


def _soonest_names(user: dict, parents: dict) -> dict[str, str]:
    """id -> o id'yi karşılayan, SKT'si en yakın dolap ürününün adı.
    Tarif "cheese" istiyorsa ve dolapta kaşar varsa: "cheese" -> "Kaşar peyniri".
    Öneri ekranında "SKT'si yaklaşan Süt'ü kullanır" yazmak için (#12)."""
    best: dict[str, tuple[int, str]] = {}
    for item in user_pantry(user):
        if item["expired"]:
            continue
        days = item["days_left"] if item["days_left"] is not None else NO_EXPIRY
        for pid in _with_ancestors(item["product_id"], parents):
            if pid not in best or days < best[pid][0]:
                best[pid] = (days, item["name"])
    return {pid: name for pid, (_, name) in best.items()}


class CookedRequest(BaseModel):
    portion: float = Field(default=1, gt=0, le=10)   # 0,5 = yarım tarif, 2 = iki katı


@app.post("/recipes/{recipe_id}/cooked")
def cooked(recipe_id: str, body: CookedRequest, user: dict = Depends(verified_user)):
    """"Yaptım" (#17): tarifteki miktarlar x porsiyon dolaptan düşülür.

    Her ürün için SKT'si en yakın dolap kaydından düşülür; yetmezse aynı ürünün sıradaki
    kaydından devam edilir. Biten ürün silinmez,
    "Bitenler"e geçer. Miktarı yazmayan ya da birimi çevrilemeyen ürünler "skipped"te listelenir.
    """
    r = recipes.find_one({"_id": recipe_id}, {"product_ids": 1, "raw_ingredients": 1})
    if not r:
        raise HTTPException(status_code=404, detail="Tarif bulunamadı.")
    known = sorted((tr_lower(p["name"]) for p in products.find({"selectable": True}, {"name": 1})),
                   key=len, reverse=True)
    amounts = recipe_amounts(r, known)
    parents = _parents()
    # SKT'si en yakın önce, bitenler hariç. Süresi geçmişler atlanır (H14): bozuk üründen
    # düşülmez, taze olan kullanılır. Öneriler de onları "elde yok" sayıyor (_owned).
    items = [i for i in user_pantry(user) if not i["expired"]]

    def need_in(item: dict, pid: str) -> float | None:
        """Tarifin bu ürün için istediği miktar, dolap kaydının kendi biriminde."""
        total = 0.0
        for kind, value in amounts[pid]:
            amount = convert(kind, value * body.portion, item["product_id"], item["category"], item["unit"])
            if amount is None:
                return None
            total += amount
        return total

    deducted, finished, skipped = [], [], []
    used_items: set[str] = set()
    for pid in dict.fromkeys(r.get("product_ids", [])):   # aynı ürün bir kez düşülür
        # Aynı üründen birden fazla kayıt olabilir (1 L + 1 L süt): SKT'si yakın olandan başlanır,
        # o yetmezse kalan miktar sıradakinden düşülür.
        candidates = [i for i in items if i["id"] not in used_items
                      and pid in _with_ancestors(i["product_id"], parents)]
        if not candidates:              # dolapta yok (ya da tuz/su gibi hep var sayılan)
            continue
        if pid not in amounts:
            used_items.add(candidates[0]["id"])
            skipped.append({"name": candidates[0]["name"], "reason": "tarifte miktarı yazmıyor"})
            continue
        left = 1.0                      # tarifin bu ürün için henüz karşılanmamış oranı
        converted = False
        for item in candidates:
            need = need_in(item, pid)
            if need is None:            # bu kaydın birimine çevrilemedi, sıradakine bak
                continue
            converted = True
            used_items.add(item["id"])
            need_here = need * left
            remaining = round(item["quantity"] - need_here, 3)
            doc = {"_id": ObjectId(item["id"])}
            if remaining <= 0:
                mark_finished(doc)
                if item["name"] not in finished:
                    finished.append(item["name"])
                left -= item["quantity"] / need if need > 0 else left
                if left <= 1e-9:
                    break
            else:
                update = {"quantity": remaining}
                if opens_on_use(item):
                    update |= open_fields(products.find_one({"_id": item["product_id"]}))
                pantry.update_one(doc, {"$set": update})
                deducted.append({
                    "name": item["name"],
                    "used_text": quantity_text(round(need_here, 2), item["unit"]),
                    "left_text": quantity_text(remaining, item["unit"]),
                })
                break
        if not converted:
            used_items.add(candidates[0]["id"])
            skipped.append({"name": candidates[0]["name"], "reason": "ölçü dolaptaki birime çevrilemedi"})
    return {"portion": body.portion, "deducted": deducted, "finished": finished, "skipped": skipped}


# H24: aynı SKT'de önce yemekler; meze, hamur işi, tatlı, içecek sonra; türü belirsizler en sonda
MEAL_COURSES = {"main", "soup", "side", "breakfast", "salad"}


def _course_tier(course: str | None) -> int:
    if course in MEAL_COURSES:
        return 0
    return 1 if course else 2


@app.get("/recommendations")
def recommendations(
    mode: str = "expiring",
    product_id: str | None = None,
    recipe_id: str | None = None,
    missing_max: int = 0,
    user: dict = Depends(verified_user),
):
    """Dolaptakilerle yapılabilecek tarifler.
    mode=expiring: SKT'si yaklaşanları kullananlar önce
    mode=ingredient&product_id=...: seçilen malzemeyi kullananlar
    mode=side&recipe_id=...: seçilen tarifin yanına uygun türdekiler (COURSE_PAIRS)
    missing_max=0..3: en fazla bu kadar zorunlu malzemesi eksik olan tarifler de gelsin (#23)"""
    if mode not in ("expiring", "ingredient", "side"):
        raise HTTPException(status_code=400, detail="mode: expiring, ingredient ya da side olmalı.")
    if not 0 <= missing_max <= 3:
        raise HTTPException(status_code=400, detail="missing_max 0 ile 3 arasında olmalı.")

    parents = _parents()
    owned = _owned(user, parents)
    names = _soonest_names(user, parents)
    always = {p["_id"] for p in products.find({"always_available": True}, {"_id": 1})}
    allowed = list(owned.keys() | always)
    allowed_set = set(allowed)

    query = {
        "fully_matched": True,
        # "elindekiler" dışında kalan zorunlu ürün sayısı en fazla missing_max olsun
        "$expr": {
            "$lte": [
                {"$size": {"$setDifference": [{"$ifNull": ["$product_ids", []]}, allowed]}},
                missing_max,
            ]
        },
        # alanı olmayan (build_products.py'nin henüz işlemediği) tarif "alerjen yok" sayılmasın
        "allergens": {"$exists": True, "$nin": user.get("allergens") or []},
        "diet": {"$in": DIET_OK[user.get("diet") or "none"]},
        "course": {"$ne": "basics"},   # H24: salça, sos, toz gibi hazırlıklar önerilmez
    }
    pair_order: list[str] = []

    if mode == "ingredient":
        if not product_id:
            raise HTTPException(status_code=400, detail="Bir malzeme seçin (product_id).")
        # "tavuk göğsü" seçildiyse genel "tavuk" isteyen tarifler de gelsin
        query["product_ids"] = {"$in": _with_ancestors(product_id, parents)}

    elif mode == "side":
        if not recipe_id:
            raise HTTPException(status_code=400, detail="Bir tarif seçin (recipe_id).")
        base = recipes.find_one({"_id": recipe_id}, {"course": 1})
        if not base:
            raise HTTPException(status_code=404, detail="Tarif bulunamadı.")
        pair_order = COURSE_PAIRS.get(base.get("course"), [])
        if base.get("course") == "basics":
            raise HTTPException(status_code=400, detail="Bu bir hazırlık tarifi (salça, sos gibi), yanına yemek önerilmiyor.")
        if not pair_order:
            raise HTTPException(status_code=400, detail="Bu tarifin türü belli olmadığı için yanına öneri yapılamıyor.")
        query["course"] = {"$in": pair_order}
        query["_id"] = {"$ne": recipe_id}

    found = []
    for r in recipes.find(query, {"title": 1, "image": 1, "category": 1, "course": 1, "product_ids": 1}):
        ids = r.get("product_ids", [])
        used = [p for p in ids if p in owned]
        if not used:  # dolaptan hiçbir şey kullanmayan tarifleri atla
            continue
        soonest_pid = min(used, key=lambda p: owned[p])
        r["_soonest_name"] = names.get(soonest_pid)
        missing = list(dict.fromkeys(p for p in ids if p not in allowed_set))
        found.append((r, owned[soonest_pid], missing))

    def sort_key(x):
        r, soonest, missing = x
        n_used = sum(1 for p in r.get("product_ids", []) if p in owned)
        if pair_order:   # "Yanına ne?": seçilen yemeğe uyan tür sırası önce (COURSE_PAIRS)
            return (len(missing), pair_order.index(r["course"]), soonest, -n_used, r["title"])
        # H24: önce SKT; aynı günse yemekler; sonra dolaptan daha çok ürün kullanan tarif
        return (len(missing), soonest, _course_tier(r.get("course")), -n_used, r["title"])

    found.sort(key=sort_key)
    # İki bölüm (tam / eksikli) ayrı ayrı sınırlanır, biri ötekini ekrandan itmesin
    complete = [x for x in found if not x[2]][:RECOMMEND_LIMIT]
    partial = [x for x in found if x[2]][:RECOMMEND_LIMIT]
    missing_names = {
        p["_id"]: p["name"]
        for p in products.find({"_id": {"$in": [m for _, _, ms in partial for m in ms]}}, {"name": 1})
    }
    return {
        "mode": mode,
        "total": len(found),
        "items": [
            {
                **recipe_summary(r),
                "course": r.get("course"),
                # tarifte kullanılan, SKT'si en yakın ürünün kalan günü (None: hepsi açılmamış)
                "soonest_days": None if soonest >= NO_EXPIRY else soonest,
                # o ürünün adı, ör. "Süt" (#12: "SKT'si yaklaşan Süt'ü kullanır")
                "soonest_product": r["_soonest_name"],
                # eksik zorunlu malzemeler (#23); boşsa tüm malzemeler dolapta
                "missing": [{"id": m, "name": missing_names.get(m, m)} for m in missing],
            }
            for r, soonest, missing in complete + partial
        ],
    }

# ---------- Günün menüsü (U21) ----------

daily_menus = db["daily_menus"]
daily_menus.create_index([("user_id", 1), ("date", 1)], unique=True)

# Her gün üç yemek: çorba, ana yemek ve yanına bir şey. Üçüncü tür günden güne değişir.
MENU_TEMPLATES = [["soup", "main", "side"], ["soup", "main", "salad"], ["soup", "main", "meze"]]
MENU_MAX_DAYS = 14
MENU_NO_REPEAT_DAYS = 7    # bir tarif bu kadar gün içinde iki kez seçilmez
MENU_KEEP_DAYS = 30        # bundan eski menüler silinir


def _menu_prefs(user: dict) -> str:
    """Menünün hangi tercihlerle seçildiği. Tercihler değişince menü yeniden seçilir."""
    return f"{user.get('diet') or 'none'}|{','.join(sorted(user.get('allergens') or []))}"


def _menu_candidates(user: dict, course: str) -> list[dict]:
    """Bu türden, kullanıcının alerjen ve diyetine uyan, malzemeleri tam eşleşmiş tarifler."""
    return list(recipes.find({
        "course": course,
        "fully_matched": True,
        "product_ids.0": {"$exists": True},
        "allergens": {"$exists": True, "$nin": user.get("allergens") or []},
        "diet": {"$in": DIET_OK[user.get("diet") or "none"]},
    }, {"title": 1, "product_ids": 1}))


def _pick_menu(day: date, pools: dict, have: set, owned: dict, taken: set) -> list[str]:
    """Günün üç tarifi: her türden eksiği en az, sonra SKT'si en yakın ürünü kullanan tarif.
    taken'daki (yakın günlerde seçilmiş) tarifler atlanır; seçilenler taken'a eklenir."""
    picked = []
    for course in MENU_TEMPLATES[day.toordinal() % len(MENU_TEMPLATES)]:
        best = None
        for r in pools.get(course, []):
            if r["_id"] in taken:
                continue
            ids = set(r.get("product_ids", []))
            used = [owned[p] for p in ids if p in owned]
            key = (len(ids - have), min(used) if used else NO_EXPIRY, r["title"])
            if best is None or key < best[0]:
                best = (key, r["_id"])
        if best:
            picked.append(best[1])
            taken.add(best[1])
    return picked


@app.get("/menu")
def daily_menu(days: int = 7, user: dict = Depends(verified_user)):
    """Bugünden başlayarak her gün için üç yemek (U21). Seçilen menü kullanıcı ve gün için
    kaydedilir, yani her açılışta değişmez. Alerjen ya da diyet değişince bugünün ve sonraki
    günlerin menüsü yeniden seçilir. Eksikler her istekte dolaba göre yeniden hesaplanır."""
    if not 1 <= days <= MENU_MAX_DAYS:
        raise HTTPException(status_code=400, detail=f"days 1 ile {MENU_MAX_DAYS} arasında olmalı.")
    start = today()
    dates = [start + timedelta(days=i) for i in range(days)]
    prefs = _menu_prefs(user)

    daily_menus.delete_many({"user_id": user["_id"],
                             "date": {"$lt": (start - timedelta(days=MENU_KEEP_DAYS)).isoformat()}})
    saved = {m["date"]: m for m in daily_menus.find({
        "user_id": user["_id"],
        "date": {"$gte": (start - timedelta(days=MENU_NO_REPEAT_DAYS)).isoformat()},
    })}
    # Tercihleri eskiyen bugün ve sonrası yeniden seçilecek
    for d in dates:
        m = saved.get(d.isoformat())
        if m and m.get("prefs") != prefs:
            del saved[d.isoformat()]

    parents = _parents()
    owned = _owned(user, parents)
    always = {p["_id"] for p in products.find({"always_available": True}, {"_id": 1})}
    have = set(owned) | always

    taken = {rid for m in saved.values() for rid in m["recipe_ids"]}
    pools = None
    for d in dates:
        key = d.isoformat()
        if key in saved:
            continue
        if pools is None:   # sadece yeni menü seçilecekse tarifler okunur
            pools = {c: _menu_candidates(user, c) for t in MENU_TEMPLATES for c in t}
        doc = {"user_id": user["_id"], "date": key, "prefs": prefs,
               "recipe_ids": _pick_menu(d, pools, have, owned, taken),
               "created_at": datetime.now(timezone.utc)}
        daily_menus.update_one({"user_id": user["_id"], "date": key}, {"$set": doc}, upsert=True)
        saved[key] = doc

    ids = list({rid for d in dates for rid in saved[d.isoformat()]["recipe_ids"]})
    docs = {r["_id"]: r for r in recipes.find(
        {"_id": {"$in": ids}}, {"title": 1, "image": 1, "category": 1, "course": 1, "product_ids": 1})}
    missing_of = {rid: list(dict.fromkeys(p for p in r.get("product_ids", []) if p not in have))
                  for rid, r in docs.items()}
    names = {p["_id"]: p["name"] for p in products.find(
        {"_id": {"$in": [m for ms in missing_of.values() for m in ms]}}, {"name": 1})}

    out = []
    for d in dates:
        dishes = []
        for rid in saved[d.isoformat()]["recipe_ids"]:
            r = docs.get(rid)
            if not r:   # tarif veritabanından silinmişse atla
                continue
            dishes.append({**recipe_summary(r),
                           "missing": [{"id": m, "name": names.get(m, m)} for m in missing_of[rid]]})
        out.append({"date": d.isoformat(), "weekday": d.isoweekday(), "dishes": dishes})
    return {"days": out}


# ---------- Asistan (#14) ----------

class ChatRequest(BaseModel):
    # "   " -> "Mesaj boş olamaz." ve yapay zekâya hiç gitmez (H20)
    message: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=500)]


@app.post("/chat")
def chat(body: ChatRequest, user: dict = Depends(verified_user)):
    # Öneri motorunun dolap bilgisi (#18): elindekiler, SKT'leri, her evde olanlar
    parents = _parents()
    return answer_chat(
        body.message.strip(), user, products, recipes,
        owned=_owned(user, parents),
        always={p["_id"] for p in products.find({"always_available": True}, {"_id": 1})},
        parents=parents,
    )