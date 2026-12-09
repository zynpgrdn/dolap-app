"""Asistan (chatbot) – POST /chat (#14).

Akış:
  1. LLM (Groq) kullanıcının cümlesinden SADECE yemek ve malzeme adlarını çıkarır.
     Tarif uydurmaz, cevap yazmaz.
  2. Malzeme adları ürün kataloğuyla eşleştirilir ("tavuk" -> chicken grubu).
  3. Tarifler veritabanından bulunur; alerjen ve diyet filtresi kodda uygulanır.
  4. Cevap metni de kodda yazılır, böylece model yanlış bir şey "söyleyemez".

#18'de 3. adım öneri motoruna (dolaptaki ürünler, SKT) bağlanacak.
"""
import json
import os
import re

import requests

from build_products import GENERIC_GROUPS
from courses import COURSES
from text_utils import canonical, tr_lower

GROQ_URL = "https://api.groq.com/openai/v1/chat/completions"
DEFAULT_MODEL = "openai/gpt-oss-120b"
MAX_RESULTS = 5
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

def _ask_llm(message: str) -> dict:
    key = os.getenv("GROQ_API_KEY")
    if not key:
        raise LLMError("GROQ_API_KEY .env dosyasında yok.")
    try:
        r = requests.post(
            GROQ_URL,
            headers={"Authorization": f"Bearer {key}"},
            json={
                "model": os.getenv("GROQ_MODEL") or DEFAULT_MODEL,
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
        raise LLMError(f"Groq'a bağlanılamadı: {e}") from e
    if r.status_code == 429:
        raise LLMError("Groq kullanım sınırı doldu (429).")
    if r.status_code != 200:
        raise LLMError(f"Groq hatası {r.status_code}: {r.text[:200]}")
    content = r.json()["choices"][0]["message"]["content"] or ""
    return _parse_json(content)


def _parse_json(content: str) -> dict:
    try:
        return json.loads(content)
    except json.JSONDecodeError:
        m = re.search(r"\{.*\}", content, re.S)   # JSON'un etrafına yazı eklediyse
        if m:
            try:
                return json.loads(m.group(0))
            except json.JSONDecodeError:
                pass
    raise LLMError(f"Model geçerli JSON döndürmedi: {content[:200]}")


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
    """Kullanıcının alerjenlerini içeren ve diyetine uymayan tarifleri eler."""
    f = {}
    allergens = user.get("allergens") or []
    if allergens:
        f["allergens"] = {"$nin": allergens}
    diet = user.get("diet")
    if diet == "vegan":
        f["diet"] = "vegan"
    elif diet == "vegetarian":
        f["diet"] = {"$in": ["vegan", "vegetarian"]}
    return f


def _rank_expr(sort_by_title_length: bool) -> dict:
    # Tam eşleşen kısa başlıklar ("Menemen") ya da az malzemeli tarifler önce gelsin
    if sort_by_title_length:
        return {"$strLenCP": "$title"}
    return {"$size": {"$ifNull": ["$product_ids", []]}}


def _search(recipes, query: dict, sort_by_title_length: bool) -> list[dict]:
    return list(recipes.aggregate([
        {"$match": query},
        {"$addFields": {"_rank": _rank_expr(sort_by_title_length)}},
        {"$sort": {"_rank": 1, "title": 1}},
        {"$limit": MAX_RESULTS},
        {"$project": {"title": 1, "image": 1, "category": 1, "course": 1}},
    ]))


def _summary(r: dict) -> dict:
    return {
        "id": r["_id"],
        "title": r["title"],
        "image": r.get("image"),
        "category": r.get("category"),
        "course": r.get("course"),
        "course_name": COURSES.get(r.get("course")),
    }


def _join(names: list[str]) -> str:
    """["Yumurta", "domates"] -> "Yumurta ve domates" (sadece ilk harf büyük)."""
    names = [tr_lower(n) for n in names]
    text = names[0] if len(names) == 1 else ", ".join(names[:-1]) + " ve " + names[-1]
    first = "İ" if text[0] == "i" else text[0].upper()
    return first + text[1:]


# ---------- Hepsi bir arada ----------

def answer_chat(message: str, user: dict, products, recipes) -> dict:
    try:
        parsed = extract(message)
    except LLMError as e:
        print(f"[CHAT] LLM hatası: {e}")
        return {
            "reply": "Şu an mesajını anlayamadım, birazdan tekrar dener misin?",
            "recipes": [],
            "understood": {"dishes": [], "ingredients": [], "unknown": []},
        }

    dishes = parsed["dishes"]
    matched, unknown, ingredient_sets = [], [], []
    for name in parsed["ingredients"]:
        node = _find_node(name, products)
        if node:
            matched.append(node["name"])
            ingredient_sets.append(_covering_ids(node, products))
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

    ingredient_query = [{"product_ids": {"$in": sorted(ids)}} for ids in ingredient_sets]
    dish_query = (
        {"$or": [{"title": {"$regex": _title_regex(d), "$options": "i"}} for d in dishes]}
        if dishes else None
    )

    found = []
    if dish_query and ingredient_query:     # "tavukla sote": ikisine birden uyanlar
        found = _search(recipes, {**prefs, **dish_query, "$and": ingredient_query}, True)
    if not found and dish_query:            # sadece yemek adı
        found = _search(recipes, {**prefs, **dish_query}, True)
    if not found and ingredient_query:      # sadece malzemeler
        found = _search(recipes, {**prefs, "$and": ingredient_query}, False)

    if found:
        if dishes and not ingredient_sets:
            reply = f"{_join(dishes)} için bulduğum tarifler:"
        elif ingredient_sets and not dishes:
            reply = f"{_join(matched)} ile yapabileceğin tarifler:"
        else:
            reply = "İşte bulduğum tarifler:"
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

    return {"reply": reply, "recipes": [_summary(r) for r in found], "understood": understood}
