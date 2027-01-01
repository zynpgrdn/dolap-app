"""Asistan (chatbot) – POST /chat (#14).

Akış:
  1. LLM (Gemini ya da Groq) kullanıcının cümlesinden SADECE yemek ve malzeme adlarını çıkarır.
     Tarif uydurmaz, cevap yazmaz.
  2. Malzeme adları ürün kataloğuyla eşleştirilir ("tavuk" -> chicken grubu).
  3. Tarifler veritabanından bulunur; alerjen ve diyet filtresi kodda uygulanır.
  4. Cevap metni de kodda yazılır, böylece model yanlış bir şey "söyleyemez".

#18: 3. adımda öneri motorunun verisi kullanılır (main.py → _owned):
  - "Elimde X ve Y var": dolaptakiler + X, Y ile EKSİKSİZ yapılabilen tarifler,
    SKT'si yaklaşan ürünü kullananlar önce. Yoksa X ve Y'yi içeren, eksiği olanlar.
  - "X yapmak istiyorum": X tarifleri; her birinde eksik malzemeler yazar,
    malzemesi tamam olanlar önce gelir.
"""
import json
import os
import re

import requests

from build_products import GENERIC_GROUPS
from courses import COURSES
from text_utils import canonical, tr_lower

# Modelle konuşan kısım sadece _ask_llm. İkisi de OpenAI uyumlu API kullandığı için
# fark sadece adres, anahtar ve model adı. .env'de LLM_PROVIDER=gemini / groq
# yazılmazsa Gemini kullanılır (sadece GROQ_API_KEY doluysa Groq).
PROVIDERS = {
    "gemini": {
        "name": "Gemini",
        "url": "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
        "key_env": "GEMINI_API_KEY",
        "model_env": "GEMINI_MODEL",
        "default_model": "gemini-flash-lite-latest",
    },
    "groq": {
        "name": "Groq",
        "url": "https://api.groq.com/openai/v1/chat/completions",
        "key_env": "GROQ_API_KEY",
        "model_env": "GROQ_MODEL",
        "default_model": "openai/gpt-oss-120b",
    },
}
MAX_RESULTS = 5
CANDIDATES = 300       # sıralamadan önce bakılan en fazla tarif
NO_EXPIRY = 10_000      # main.py'deki ile aynı: SKT'si başlamamış ürün
MAX_NAMES = 6           # LLM'den gelen en fazla yemek / malzeme sayısı

SYSTEM_PROMPT = """Sen bir yemek tarifi uygulamasında kullanıcının mesajını çözümleyen bir yardımcısın.
Kullanıcının Türkçe mesajından şunları çıkar:
- "dishes": yapmak istediği yemeklerin adları. Örnek: "menemen", "mercimek çorbası", "tavuk sote".
- "ingredients": elinde olduğunu söylediği ya da kullanmak istediği malzemeler.
  Tekil ve yalın halde yaz: "yumurtalarım var" -> "yumurta", "domatesleri" -> "domates".
  Miktarları ve sıfatları at, ama ürünün adının parçasıysa koru: "2 tane kırmızı biber" -> "kırmızı biber".

Kurallar:
- Tarif önerme, açıklama ya da cevap yazma.
- Sadece şu biçimde JSON döndür: {"dishes": [...], "ingredients": [...]}
- Mesajda olmayan bir şeyi ekleme. Bulamadığın alanı boş liste bırak.
- Mesaj yemekle ilgili değilse iki listeyi de boş bırak.

Örnekler:
"Elimde yumurta ve domates var, ne yapabilirim?" -> {"dishes": [], "ingredients": ["yumurta", "domates"]}
"Akşama mercimek çorbası yapmak istiyorum" -> {"dishes": ["mercimek çorbası"], "ingredients": []}
"Tavukla sote yapsam?" -> {"dishes": ["sote"], "ingredients": ["tavuk"]}
"Merhaba nasılsın" -> {"dishes": [], "ingredients": []}"""


class LLMError(Exception):
    pass


# ---------- 1. Mesajı çözümle ----------

def _provider() -> dict:
    chosen = (os.getenv("LLM_PROVIDER") or "").strip().lower()
    if not chosen:
        # Varsayılan Gemini; sadece Groq anahtarı varsa Groq
        only_groq = os.getenv("GROQ_API_KEY") and not os.getenv("GEMINI_API_KEY")
        chosen = "groq" if only_groq else "gemini"
    if chosen not in PROVIDERS:
        raise LLMError(f"LLM_PROVIDER '{chosen}' bilinmiyor (gemini ya da groq olmalı).")
    return PROVIDERS[chosen]


def _ask_llm(message: str) -> dict:
    p = _provider()
    key = (os.getenv(p["key_env"]) or "").strip()
    if not key:
        raise LLMError(f"{p['key_env']} .env dosyasında yok.")
    try:
        r = requests.post(
            p["url"],
            headers={"Authorization": f"Bearer {key}"},
            json={
                "model": os.getenv(p["model_env"]) or p["default_model"],
                "messages": [
                    {"role": "system", "content": SYSTEM_PROMPT},
                    {"role": "user", "content": message},
                ],
                "temperature": 0,
                "response_format": {"type": "json_object"},
            },
            timeout=20,
        )
    except requests.RequestException as e:
        raise LLMError(f"{p['name']}'a bağlanılamadı: {e}") from e
    if r.status_code == 429:
        raise LLMError(f"{p['name']} kullanım sınırı doldu (429).")
    if r.status_code != 200:
        raise LLMError(f"{p['name']} hatası {r.status_code}: {r.text[:300]}")
    content = r.json()["choices"][0]["message"]["content"] or ""
    return _parse_json(content)


def _parse_json(content: str) -> dict:
    data = None
    try:
        data = json.loads(content)
    except json.JSONDecodeError:
        m = re.search(r"\{.*\}", content, re.S)   # JSON'un etrafına yazı eklediyse
        if m:
            try:
                data = json.loads(m.group(0))
            except json.JSONDecodeError:
                pass
    # Model liste, sayı ya da düz metin dönerse sunucu çökmesin, "anlayamadım" desin (H19)
    if not isinstance(data, dict):
        raise LLMError(f"Model geçerli JSON döndürmedi: {content[:200]}")
    return data


def _clean_names(value) -> list[str]:
    if not isinstance(value, list):
        return []
    names = []
    for v in value:
        if isinstance(v, str):
            n = re.sub(r"\s+", " ", tr_lower(v)).strip(" .,!?")
            if 2 <= len(n) <= 40 and n not in names:
                names.append(n)
    return names[:MAX_NAMES]


def extract(message: str) -> dict:
    data = _ask_llm(message)
    return {
        "dishes": _clean_names(data.get("dishes")),
        "ingredients": _clean_names(data.get("ingredients")),
    }


# ---------- 2. Malzemeleri katalogla eşleştir ----------

_PLURAL = re.compile(r"(lar|ler|ları|leri)$")


def _find_node(name: str, products) -> dict | None:
    """Ad -> ürün ya da grup kaydı. "tavuk" -> chicken, "kaşar" -> kasar-peyniri."""
    candidates = [name, canonical(name)]
    stripped = _PLURAL.sub("", name)
    if stripped != name and len(stripped) >= 2:
        candidates += [stripped, canonical(stripped)]
    for c in candidates:
        group_id = GENERIC_GROUPS.get(c)
        if group_id:
            doc = products.find_one({"_id": group_id})
            if doc:
                return doc
        doc = products.find_one({"search_terms": c})
        if doc:
            return doc
    return None


def _covering_ids(node: dict, products) -> set[str]:
    """Bu malzemeyi tarifte karşılayan id'ler.

    Ürün ("tavuk göğsü"): kendisi + üstündeki gruplar (tarif "tavuk" diyorsa da uyar).
    Grup ("tavuk"): kendisi + altındaki bütün ürünler.
    """
    ids = {node["_id"]}
    if node.get("selectable", True):
        parent = node.get("parent")
        while parent:
            ids.add(parent)
            p = products.find_one({"_id": parent}, {"parent": 1})
            parent = p.get("parent") if p else None
    else:
        frontier = [node["_id"]]
        while frontier:
            children = list(products.find({"parent": {"$in": frontier}}, {"_id": 1}))
            frontier = [c["_id"] for c in children if c["_id"] not in ids]
            ids.update(frontier)
    return ids


# ---------- 3. Tarifleri bul ----------

def _title_regex(q: str) -> str:
    """Türkçe i/ı/İ/I farkını yok sayan arama deseni (main.py'deki ile aynı)."""
    return "".join("[iıİI]" if ch in "iıİI" else re.escape(ch) for ch in q.strip())


def preference_filter(user: dict) -> dict:
    """Kullanıcının alerjenlerini içeren ve diyetine uymayan tarifleri eler.

    build_products.py henüz işlemediği tariflerde "allergens"/"diet" alanı yoktur.
    MongoDB'de {"$nin": [...]} alanı olmayan belgeyi de eşleştirdiği için bu tarifler
    "alerjen yok" sanılıyordu; alanı olmayan tarifler hiç gösterilmez.
    """
    f = {"allergens": {"$exists": True}, "diet": {"$exists": True}}
    allergens = user.get("allergens") or []
    if allergens:
        f["allergens"]["$nin"] = allergens
    diet = user.get("diet")
    if diet == "vegan":
        f["diet"] = "vegan"
    elif diet == "vegetarian":
        f["diet"] = {"$in": ["vegan", "vegetarian"]}
    return f


def _ancestors(pid: str, parents: dict) -> list[str]:
    """kasar-peyniri -> [kasar-peyniri, cheese, dairy] (main.py → _with_ancestors)."""
    chain = []
    while pid and pid not in chain:
        chain.append(pid)
        pid = parents.get(pid)
    return chain


class Kitchen:
    """Kullanıcının elindekiler: dolap (öneri motorundan) + her evde olanlar
    (tuz, su...) + mesajda "elimde var" dediği malzemeler."""

    def __init__(self, owned: dict[str, int], always: set[str], parents: dict):
        self.owned = owned          # id -> SKT'ye kalan gün (dolaptakiler ve üst grupları)
        self.parents = parents
        self.have = set(owned) | set(always)

    def add_mentioned(self, node: dict, covering: set[str]) -> None:
        self.have.update(_ancestors(node["_id"], self.parents))
        if not node.get("selectable", True):
            # "elimde tavuk var" -> göğüs, but... hangisini isteyen tarif olursa olsun karşılanır
            self.have.update(covering)

    def missing(self, r: dict) -> list[str]:
        return [p for p in r.get("product_ids", []) if p not in self.have]

    def soonest(self, r: dict) -> int:
        """Tarifte kullanılan, dolaptaki ürünlerin SKT'si en yakın olanı."""
        return min((self.owned[p] for p in r.get("product_ids", []) if p in self.owned),
                   default=NO_EXPIRY)


def _is_basic(r: dict) -> bool:
    """Salça, sos, toz gibi "ev yapımı temel" tarifler: istenmedikçe sona."""
    return r.get("course") == "basics"


_FIELDS = {"title": 1, "image": 1, "category": 1, "course": 1,
           "product_ids": 1, "fully_matched": 1}


def _find(recipes, query: dict) -> list[dict]:
    return list(recipes.find(query, _FIELDS).limit(CANDIDATES))


def _names(ids: set[str], products) -> dict[str, str]:
    return {p["_id"]: tr_lower(p["name"])
            for p in products.find({"_id": {"$in": sorted(ids)}}, {"name": 1})}


def _note(r: dict, missing: list[str], names: dict[str, str]) -> str | None:
    """Kartın alt satırı: "Ana yemek · ✓ Malzemeler tamam" ya da "Çorba · Eksik: soğan"."""
    parts = []
    course = COURSES.get(r.get("course"))
    if course:
        parts.append(course)
    if missing:
        shown = [names.get(m, m) for m in missing[:3]]
        more = f" +{len(missing) - 3}" if len(missing) > 3 else ""
        parts.append("Eksik: " + ", ".join(shown) + more)
    elif r.get("fully_matched"):
        parts.append("✓ Malzemeler tamam")
    return " · ".join(parts) or None


def _summaries(found: list[dict], kitchen: Kitchen, products) -> list[dict]:
    missing_of = {r["_id"]: kitchen.missing(r) for r in found}
    names = _names({m for ms in missing_of.values() for m in ms}, products)
    out = []
    for r in found:
        missing = missing_of[r["_id"]]
        out.append({
            "id": r["_id"],
            "title": r["title"],
            "image": r.get("image"),
            "category": r.get("category"),
            "course": r.get("course"),
            "course_name": COURSES.get(r.get("course")),
            "can_make": bool(r.get("fully_matched")) and not missing,
            "missing": [names.get(m, m) for m in missing],
            "note": _note(r, missing, names),
        })
    return out


def _join(names: list[str]) -> str:
    """["Yumurta", "domates"] -> "Yumurta ve domates" (sadece ilk harf büyük)."""
    names = [tr_lower(n) for n in names]
    text = names[0] if len(names) == 1 else ", ".join(names[:-1]) + " ve " + names[-1]
    first = "İ" if text[0] == "i" else text[0].upper()
    return first + text[1:]


# ---------- Hepsi bir arada ----------

def answer_chat(message: str, user: dict, products, recipes,
                owned: dict[str, int] | None = None,
                always: set[str] | None = None,
                parents: dict | None = None) -> dict:
    """owned/always/parents main.py'deki öneri motorundan gelir (dolap bilgisi)."""
    try:
        parsed = extract(message)
    except LLMError as e:
        print(f"[CHAT] LLM hatası: {e}")
        return {
            "reply": "Şu an mesajını anlayamadım, birazdan tekrar dener misin?",
            "recipes": [],
            "understood": {"dishes": [], "ingredients": [], "unknown": []},
        }

    kitchen = Kitchen(owned or {}, always or set(), parents or {})
    dishes = parsed["dishes"]
    matched, unknown, ingredient_sets = [], [], []
    for name in parsed["ingredients"]:
        node = _find_node(name, products)
        if node:
            matched.append(node["name"])
            covering = _covering_ids(node, products)
            ingredient_sets.append(covering)
            kitchen.add_mentioned(node, covering)
        else:
            unknown.append(name)

    understood = {"dishes": dishes, "ingredients": matched, "unknown": unknown}
    prefs = preference_filter(user)

    if not dishes and not ingredient_sets:
        if unknown:
            reply = (f"{_join(unknown)} malzemesini tanıyamadım. "
                     "Başka bir adla yazmayı dener misin?")
        else:
            reply = ("Ne pişirmek istediğini ya da elinde hangi malzemeler olduğunu "
                     "yazarsan sana tarif bulayım.")
        return {"reply": reply, "recipes": [], "understood": understood}

    uses_all = [{"product_ids": {"$in": sorted(ids)}} for ids in ingredient_sets]
    dish_query = (
        {"$or": [{"title": {"$regex": _title_regex(d), "$options": "i"}} for d in dishes]}
        if dishes else None
    )

    def by_dish(found):
        # malzemesi tamam olanlar, sonra eksiği az olanlar, sonra kısa başlıklar ("Menemen")
        return sorted(found, key=lambda r: (len(kitchen.missing(r)),
                                            not r.get("fully_matched"),
                                            len(r["title"]), r["title"]))

    found, complete = [], False
    if dish_query:
        query = {**prefs, **dish_query}
        if uses_all:                                  # "tavukla sote"
            found = by_dish(_find(recipes, {**query, "$and": uses_all}))
        if not found:
            found = by_dish(_find(recipes, query))
    else:
        # 1) Dolaptakiler + yazdıklarıyla EKSİKSİZ yapılabilenler (öneri motoru gibi)
        makeable = _find(recipes, {
            **prefs,
            "fully_matched": True,
            "$and": uses_all + [
                {"product_ids": {"$not": {"$elemMatch": {"$nin": sorted(kitchen.have)}}}},
            ],
        })
        if makeable:
            complete = True
            # SKT'si yakın ürünü kullananlar önce; sonra elindekilerden çoğunu
            # kullanan "doyurucu" tarifler. Salça, sos gibi temel tarifler en sona.
            found = sorted(makeable, key=lambda r: (_is_basic(r), kitchen.soonest(r),
                                                    -len(r.get("product_ids", [])), r["title"]))
        else:
            # 2) Yazdıklarını içeren ama eksiği olanlar, eksiği az olan önce
            found = sorted(_find(recipes, {**prefs, "$and": uses_all}),
                           key=lambda r: (_is_basic(r), len(kitchen.missing(r)),
                                          -len(r.get("product_ids", [])), r["title"]))
    found = found[:MAX_RESULTS]

    if found:
        if dishes and not ingredient_sets:
            reply = f"{_join(dishes)} için bulduğum tarifler:"
        elif dishes:
            reply = "İşte bulduğum tarifler:"
        elif complete:
            listed = ", ".join(tr_lower(m) for m in matched)
            reply = (f"Dolabındakiler ve yazdıklarınla ({listed}) eksiksiz yapabileceğin tarifler"
                     + (", SKT'si yaklaşanları kullananlar önce:" if kitchen.owned else ":"))
        else:
            reply = (f"Elindekilerle eksiksiz yapabileceğin bir tarif bulamadım. "
                     f"{_join(matched)} içeren, birkaç malzemesi eksik tarifler:")
        notes = []
        if unknown:
            notes.append(f"{_join(unknown)} malzemesini tanıyamadığım için hesaba katmadım.")
        if prefs:
            notes.append("Alerjen ve beslenme tercihlerine uygun olanları seçtim.")
        if notes:
            reply = " ".join(notes) + "\n" + reply
    else:
        reply = "Bununla ilgili bir tarif bulamadım."
        if prefs:
            reply += " Alerjen ve beslenme tercihlerine uyanlara baktım."
        reply += " Başka bir yemek ya da malzeme yazmayı dener misin?"

    return {"reply": reply, "recipes": _summaries(found, kitchen, products),
            "understood": understood}