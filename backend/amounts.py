"""Tarif satırlarındaki miktarları okuyup dolaptaki birime çevirir ("Yaptım", #17).

"2 su bardağı un" -> 400 ml -> (un için 1 ml ≈ 0,6 g) -> 240 g.
Dolapta un "1 paket" olarak duruyorsa: 240 g / 1000 g = 0,24 paket düşülür.

Ölçüler tahminidir (bir su bardağı unun ağırlığı elemeye göre değişir), ama
kullanıcının dolabındaki miktarı makul biçimde azaltmaya yeter. Çevrilemeyen satırlar
(ör. "göz kararı tuz", birimi tabloda olmayan ürünler) atlanır ve kullanıcıya listelenir.
"""
import re

from build_products import GENERIC_GROUPS, sound_key, without_possessive
from text_utils import ingredient_names, is_optional, resolve, section_header, slugify, tr_lower

# ---------- Satırdaki sayı ----------

_WORD_NUMBERS = {
    "yarım": 0.5, "çeyrek": 0.25, "bir": 1, "iki": 2, "üç": 3, "dört": 4, "beş": 5,
    "altı": 6, "yedi": 7, "sekiz": 8, "dokuz": 9, "on": 10,
}
# "1,5" "1.5" "1/2" "2-3" "1 buçuk"
_NUMBER_RE = re.compile(
    r"^\s*(\d+(?:[.,]\d+)?(?:\s*/\s*\d+)?)(?:\s*[-–]\s*(\d+(?:[.,]\d+)?))?(\s+buçuk)?"
)


def _to_float(text: str) -> float:
    text = text.replace(",", ".").replace(" ", "")
    if "/" in text:
        a, b = text.split("/")
        return float(a) / float(b) if float(b) else 0
    return float(text)


# "½" gibi tek karakterlik kesirler; "1½" -> "1 1/2" yapılıp aşağıdaki kurala bırakılır
_UNICODE_FRACTIONS = {"½": "1/2", "¼": "1/4", "¾": "3/4", "⅓": "1/3", "⅔": "2/3", "⅛": "1/8"}
# "1 1/2" (tam sayı + kesir)
_MIXED_RE = re.compile(r"^\s*(\d+)\s+(\d+)\s*/\s*(\d+)")


def _leading_number(text: str) -> tuple[float | None, str]:
    """Satırın başındaki miktar ve geri kalanı. Sayı yoksa (None, metin)."""
    text = text.replace("⁄", "/")                       # kesir çizgisi
    for ch, frac in _UNICODE_FRACTIONS.items():
        text = text.replace(ch, f" {frac} ")
    text = text.strip()
    m = _MIXED_RE.match(text)
    if m and float(m.group(3)):                          # "1 1/2 su bardağı" -> 1,5
        value = int(m.group(1)) + int(m.group(2)) / int(m.group(3))
        return value, text[m.end():].strip()
    m = _NUMBER_RE.match(text)
    if m:
        value = _to_float(m.group(1))
        if m.group(2):                      # "2-3 diş" -> 2,5
            value = (value + _to_float(m.group(2))) / 2
        if m.group(3):                      # "1 buçuk" -> 1,5
            value += 0.5
        return value, text[m.end():].strip()
    first, _, rest = text.strip().partition(" ")
    if first in _WORD_NUMBERS:
        value = _WORD_NUMBERS[first]
        if rest.startswith("buçuk"):
            value += 0.5
            rest = rest[len("buçuk"):].strip()
        return value, rest
    return None, text


# ---------- Ölçü birimi ----------
# (satırdaki yazım, tür, çarpan): tür ml / g / adet / paket / diş / demet
_UNITS = [
    ("su bardağı", "ml", 200), ("su bardak", "ml", 200), ("çay bardağı", "ml", 100),
    ("kahve fincanı", "ml", 70), ("fincan", "ml", 70), ("kase", "ml", 250),
    ("yemek kaşığı", "ml", 15), ("çorba kaşığı", "ml", 15), ("tatlı kaşığı", "ml", 10), ("çay kaşığı", "ml", 5),
    ("kahve kaşığı", "ml", 2.5), ("litre", "ml", 1000), ("lt", "ml", 1000), ("l", "ml", 1000),
    ("mililitre", "ml", 1), ("ml", "ml", 1), ("cc", "ml", 1),
    ("kilogram", "g", 1000), ("kilo", "g", 1000), ("kg", "g", 1000),
    ("gram", "g", 1), ("gr", "g", 1), ("g", "g", 1),
    ("adet", "adet", 1), ("tane", "adet", 1), ("dilim", "adet", 1),
    ("paket", "paket", 1), ("poşet", "paket", 1), ("kutu", "paket", 1), ("kavanoz", "paket", 1),
    ("diş", "diş", 1), ("demet", "demet", 1), ("bağ", "demet", 1),
    # tek başına yazılanlar ("1 kaşık un", "1 bardak süt") ve el ölçüleri
    ("kaşık", "ml", 15), ("bardak", "ml", 200), ("avuç", "ml", 40),
    ("tutam", "g", 0.5), ("çimdik", "g", 0.5),
]

# Sayı ile birim arasına giren sözcükler: "1 tepeleme yemek kaşığı", "2 büyük su bardağı".
# Bunlar atlanır ki birim bulunabilsin (yoksa "1 tane un" sanılıyordu). Değer = çarpan.
_MODIFIERS = {
    "tepeleme": 1.5, "tepeli": 1.5, "silme": 1.0, "dolu": 1.0, "dolusu": 1.0,
    "büyük": 1.0, "küçük": 1.0, "orta": 1.0, "boy": 1.0, "iri": 1.0, "ufak": 1.0,
    "kocaman": 1.0, "yarısı": 1.0,
}
_UNIT_RE = re.compile(
    r"^(" + "|".join(re.escape(u) for u, _, _ in sorted(_UNITS, key=lambda x: -len(x[0]))) + r")\b"
)
_UNIT_INFO = {u: (kind, factor) for u, kind, factor in _UNITS}


def parse_amount(line: str) -> tuple[str, float] | None:
    """"2 su bardağı un" -> ("ml", 400). Sayı yoksa None. Birim yoksa adet sayılır ("3 yumurta")."""
    text = tr_lower(line)
    value, rest = _leading_number(text)
    if value is None or value <= 0:
        return None
    while True:                     # "tepeleme", "büyük" gibi sözcükleri atla
        word, _, after = rest.partition(" ")
        if word not in _MODIFIERS:
            break
        value *= _MODIFIERS[word]
        rest = after.strip()
    m = _UNIT_RE.match(rest)
    if not m:
        return ("adet", value)
    kind, factor = _UNIT_INFO[m.group(1)]
    return (kind, value * factor)


# ---------- Ürüne göre çeviri tabloları (tahmini) ----------

# 1 ml kaç gram
DENSITY = {
    "bugday-unu": 0.6, "misir-unu": 0.6, "pirinc-unu": 0.6, "tam-bugday-unu": 0.6,
    "toz-seker": 0.85, "esmer-seker": 0.8, "pudra-sekeri": 0.55, "tuz": 1.2,
    "pirinc": 0.85, "bulgur": 0.75, "koftelik-bulgur": 0.75, "irmik": 0.7, "nisasta": 0.6,
    "misir-nisastasi": 0.6, "kakao": 0.45, "galeta-unu": 0.45, "yulaf-ezmesi": 0.4,
    "kirmizi-mercimek": 0.8, "yesil-mercimek": 0.8, "nohut": 0.8, "sut": 1.03, "su": 1.0,
    "sivi-yag": 0.92, "zeytinyagi": 0.92, "tereyagi": 0.95, "margarin": 0.95, "krema": 1.0,
    "sivi-krema": 1.0, "yogurt": 1.05, "suzme-yogurt": 1.1, "bal": 1.4, "pekmez": 1.4,
    "tahin": 1.0, "domates-salcasi": 1.1, "biber-salcasi": 1.1, "ceviz": 0.45, "findik": 0.55,
    "kabartma-tozu": 0.9, "karbonat": 0.9, "kuru-maya": 0.6, "instant-maya": 0.6,
}
DENSITY_BY_CATEGORY = {"spices": 0.5, "oils": 0.92, "dairy": 1.0, "grains": 0.7,
                       "legumes": 0.8, "nuts": 0.5, "sauces": 1.1, "bakery": 0.6}

# 1 adet kaç gram
PIECE_GRAMS = {
    "yumurta": 55, "sogan": 120, "kirmizi-sogan": 120, "mor-sogan": 120, "domates": 130,
    "patates": 180, "limon": 100, "havuc": 80, "patlican": 250, "kabak": 200, "biber": 120,
    "yesil-biber": 25, "sivri-biber": 15, "carliston-biber": 20, "kapya-biber": 120,
    "kirmizi-biber": 120, "sarimsak": 50, "elma": 170, "muz": 120, "portakal": 200,
    "salatalik": 150, "armut": 170, "ayva": 300, "seftali": 150, "kivi": 75, "avokado": 170,
    "tavuk-but": 200, "tavuk-gogsu": 250, "pirasa": 200, "kereviz": 400, "lahana": 1000,
    "karnabahar": 800, "brokoli": 400, "marul": 400, "enginar": 250, "pancar": 200,
}
# 1 paket kaç gram (ya da ml)
PACK_GRAMS = {
    "bugday-unu": 1000, "toz-seker": 1000, "pudra-sekeri": 250, "kabartma-tozu": 10,
    "vanilin": 5, "vanilya-sekeri": 5, "kuru-maya": 10, "instant-maya": 10, "yas-maya": 42,
    "makarna": 500, "eriste": 500, "tel-sehriye": 500, "arpa-sehriye": 500, "pirinc": 1000,
    "bulgur": 1000, "krema": 200, "sivi-krema": 200, "krem-santi": 75, "labne": 200,
    "kakao": 100, "nisasta": 200, "misir-nisastasi": 200, "puding-tozu": 120, "tereyagi": 250,
    "margarin": 250, "yufka": 500, "milfoy": 1000, "galeta-unu": 200, "sut": 1000,
    "yogurt": 1000, "kasar-peyniri": 400, "beyaz-peynir": 500, "irmik": 500, "kadayif": 500,
    "kirmizi-mercimek": 1000, "yesil-mercimek": 1000, "nohut": 1000, "lor-peyniri": 500,
}
CLOVE_GRAMS = 5          # 1 diş sarımsak
CLOVES_PER_HEAD = 10     # 1 baş (adet) sarımsak


def _density(pid: str, category: str | None) -> float:
    return DENSITY.get(pid) or DENSITY_BY_CATEGORY.get(category or "", 0.8)


def _to_grams(kind: str, value: float, pid: str, category: str | None) -> float | None:
    if kind == "g":
        return value
    if kind == "ml":
        return value * _density(pid, category)
    if kind == "adet":
        return value * PIECE_GRAMS[pid] if pid in PIECE_GRAMS else None
    if kind == "paket":
        return value * PACK_GRAMS[pid] if pid in PACK_GRAMS else None
    if kind == "diş":
        return value * CLOVE_GRAMS
    return None


def convert(kind: str, value: float, pid: str, category: str | None, unit: str) -> float | None:
    """Tariften okunan (tür, değer)ı dolaptaki ürünün birimine çevirir. Çevrilemezse None."""
    # Aynı tür: doğrudan
    if unit == "adet" and kind in ("adet", "demet"):
        return value
    if unit == "adet" and kind == "diş":                    # sarımsak: diş -> baş
        return value / CLOVES_PER_HEAD
    if unit == "paket" and kind == "paket":
        return value
    # Paket ile adet çoğu üründe aynı şey ("1 paket vanilin" = dolapta "1 adet vanilin")
    if (unit, kind) in (("adet", "paket"), ("paket", "adet")) and pid not in PIECE_GRAMS:
        return value
    if unit == "ml" and kind == "ml":
        return value
    if unit == "l" and kind == "ml":
        return value / 1000
    if unit in ("ml", "l") and kind == "g":
        ml = value / _density(pid, category)
        return ml if unit == "ml" else ml / 1000
    # Gerisi gram üzerinden
    grams = _to_grams(kind, value, pid, category)
    if grams is None:
        return None
    if unit == "g":
        return grams
    if unit == "kg":
        return grams / 1000
    if unit == "adet":
        return grams / PIECE_GRAMS[pid] if pid in PIECE_GRAMS else None
    if unit == "paket":
        return grams / PACK_GRAMS[pid] if pid in PACK_GRAMS else None
    if unit in ("ml", "l"):
        ml = grams / _density(pid, category)
        return ml if unit == "ml" else ml / 1000
    return None


# ---------- Tarif satırı -> ürün ----------

def _same_product(name: str, product_id: str) -> bool:
    """Satırdaki ad ile ürün id'si aynı ürün mü? build_products.py'nin birleştirdiği
    yazılışlar: "cherry domates" / "çeri domatesi" -> ceri-domates, "biber salça" -> biber-salcasi."""
    pid_name = product_id.replace("-", " ")
    keys = {sound_key(n) for n in [pid_name, *without_possessive(pid_name)]}
    return any(sound_key(n) in keys for n in [name, *without_possessive(name)])


def line_products(line: str, recipe_ids: set[str], known_names: list[str]) -> list[str]:
    """Satırdaki ürün id'leri (tarifin product_ids'i içinden)."""
    found = []
    for name in ingredient_names(line):
        candidates = [slugify(name), GENERIC_GROUPS.get(name)]
        candidates += [slugify(n) for n in resolve(name, known_names)]
        hit = next((c for c in candidates if c and c in recipe_ids and c not in found), None)
        if hit is None:   # farklı yazılış ("çeri domatesi" satırı, tarifte ceri-domates)
            hit = next((r for r in sorted(recipe_ids) if r not in found and _same_product(name, r)), None)
        if hit:
            found.append(hit)
    return found


_ALT_RE = re.compile(r"\s+(veya|ya da|yahut)\s+.*$", re.IGNORECASE)


def main_part(line: str) -> str:
    """Parantez içini ve "veya ..." alternatifini atar:
    "20 kg domates (veya kırmızı biber)" -> "20 kg domates"."""
    line = re.sub(r"\([^)]*\)", " ", line)
    return _ALT_RE.sub("", line).strip()


def recipe_amounts(recipe: dict, known_names: list[str]) -> dict[str, list[tuple[str, float]]]:
    """Tarifin zorunlu satırlarından ürün id -> [(tür, değer), ...] (bir porsiyon için).
    Miktarı olmayan ya da birden fazla ürün geçen satırlar (ör. "tuz, karabiber") atlanır."""
    recipe_ids = set(recipe.get("product_ids", []))
    amounts: dict[str, list[tuple[str, float]]] = {}
    in_optional_section = False
    for line in recipe.get("raw_ingredients") or recipe.get("ingredients", []):
        header = section_header(line)
        if header is not None:              # "Üzeri için:" gibi başlık satırı
            in_optional_section = header
            continue
        if in_optional_section or is_optional(line):
            continue
        pids = line_products(main_part(line), recipe_ids, known_names)
        parsed = parse_amount(line)
        if len(pids) != 1 or parsed is None:
            continue
        amounts.setdefault(pids[0], []).append(parsed)
    return amounts