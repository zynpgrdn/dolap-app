"""Her tarife türünü (course) yazar: ana yemek, çorba, salata, pilav/makarna, meze...

Önce scrape edilen `category` alanına, sonra tarif başlığına, en son malzemelere bakar.
(Scrape edilen kategori çoğunlukla sadece "Tarifler"; asıl iş başlıktan çıkıyor.)
Kuralları değiştirince tekrar çalıştırman yeterli:
    py -3.10 courses.py
"""
import os
import re
from collections import Counter

from dotenv import load_dotenv
from pymongo import MongoClient, UpdateOne

from text_utils import tr_lower

# Tür id'leri ve ekranda görünecek adları
COURSES = {
    "main": "Ana yemek",
    "soup": "Çorba",
    "salad": "Salata",
    "side": "Pilav / Makarna",
    "meze": "Meze / Zeytinyağlı",
    "pastry": "Hamur işi",
    "dessert": "Tatlı",
    "breakfast": "Kahvaltılık",
    "drink": "İçecek",
    "basics": "Ev yapımı temel (salça, sos...)",
}

# "Yanına ne yapsam" modu: seçilen tarifin türü -> yanına önerilecek türler (sırayla)
COURSE_PAIRS = {
    "main": ["soup", "salad", "side", "meze"],
    "soup": ["main", "salad", "pastry"],
    "side": ["main", "salad"],
    "salad": ["main", "soup", "pastry"],
    "meze": ["main", "salad"],
    "pastry": ["soup", "salad", "drink"],
    "breakfast": ["pastry", "drink"],
    "dessert": ["drink"],
    "drink": ["dessert", "pastry"],
    "basics": [],   # salça, sos gibi hazırlıkların yanına yemek önerilmez
}

# Anahtar kelimeler. Türler bu sırayla denenir: ilk eşleşen kazanır.
# Böylece "Tavuk Çorbası" çorba, "Tavuklu Salata" salata olur (ana yemekten önce bakılır).
# Kelimeler ek alabilir: "çorba" -> "çorbası", "börek" -> "börekleri".
# Ünsüz yumuşaması olanların iki hali de yazılır: "börek"/"böreğ", "kebap"/"kebab".
COURSE_KEYWORDS = [
    ("drink", ["içecek", "içeceğ", "latte", "cold brew", "chai", "karpuz suyu", "smoothie", "limonata", "kokteyl", "milkshake", "ayran", "şurup",
               "frozen", "hoşaf", "kompost", "detoks", "soğuk çay", "sıcak çikolata", "salep",
               "boza", "şerbet", "affogato", "altın süt", "kahvesi", "çayı"]),
    ("dessert", ["tatlı", "kek", "kurabiye", "pasta", "sütlaç", "muhallebi", "puding",
                 "cheesecake", "baklava", "dondurma", "revani", "kazandibi", "tiramisu",
                 "brownie", "sufle", "helva", "lokma", "profiterol", "trileçe", "magnolia",
                 "tart", "turta", "browni", "cupcake", "muffin", "kadayıf", "künefe",
                 "şekerpare", "tulumba", "güllaç", "aşure", "keşkül", "çikolata", "irmik tatlı",
                 "kup", "pişmaniye", "lokum", "reçel", "tavuk göğsü", "gofret", "pestil"]),
    ("soup", ["çorba"]),
    ("salad", ["salata", "kısır", "piyaz", "cacık", "tarator"]),
    ("breakfast", ["kahvaltı", "kahvaltılık", "menemen", "omlet", "pankek", "pancake", "krep", "yumurta",
                   "kaygana", "granola", "sucuklu yumurta", "bowl", "çemen"]),
    ("pastry", ["hamur iş", "börek", "böreğ", "poğaça", "pide", "pizza", "açma", "ekmek",
                "ekmeğ", "gözleme", "lahmacun", "simit", "çörek", "çöreğ", "bazlama",
                "pişi", "katmer", "milföy", "focaccia", "kiş", "sandviç", "tost", "dürüm",
                "bisküvi"]),
    ("side", ["pilav", "makarna", "erişte", "spagetti", "noodle", "şehriye", "kuskus",
              "bulgur", "risotto", "lazanya"]),
    ("meze", ["meze", "zeytinyağlı", "aperatif", "ara sıcak", "humus", "haydari", "atom",
              "ezme", "dolma", "sarma", "turşu", "dip sos", "fava", "mücver", "cips",
              "atıştırmalık", "atıştırmalığ", "kanape", "çiğ köfte", "mercimek köfte", "kroket",
              "chips", "kızartma", "dip", "tartar", "mütebbel", "közleme", "tuzlama", "ikramlık",
              "kestane", "başlangıç", "çubuk", "çerez", "patlamış mısır"]),
    ("main", ["yemek", "yemeğ", "et", "tavuk", "piliç", "balık", "köfte", "kebap", "kebab",
              "kavurma", "sote", "güveç", "musakka", "mantı", "haşlama", "tencere",
              "karnıyarık", "beğendi", "kıyma", "kuşbaşı", "biftek", "bonfile", "pirzola", "hindi",
              "somon", "levrek", "hamsi", "karides", "fajita", "burger", "hamburger",
              "kumpir", "taco", "köri", "türlü", "yahni", "tas kebab", "kapama", "rosto",
              "şiş", "dürüm", "nohut", "kuru fasulye", "barbunya", "mercimek", "patates",
              "ıspanak", "pırasa", "bamya", "fasulye", "kabak", "patlıcan", "enginar",
              "lahana", "karnabahar", "brokoli", "mantar", "bezelye", "sıkma", "paça", "xeşil"]),
    # En sona: "Soslu Tavuk" önce ana yemek olur, sadece "Domates Sosu" gibi başlıklar buraya düşer
    ("basics", ["salça", "salçası", "sos", "sosu", "domates tozu", "biber tozu",
                "sarımsak tozu", "soğan tozu", "mayonez", "ketçap", "hardal", "sirke",
                "baharat karışımı", "ekşi maya", "yoğurt mayalama", "ev yapımı yoğurt",
                "tereyağı yapımı", "kurutma", "kurutulmuş domates", "pesto", "konserve",
                "saklama", "muhafaza", "dondurucu", "buzluk", "kurulur", "kurma", "ekşileme",
                "pekmez", "marmelat", "yoğurt tarif", "yoğurt yapımı", "hamuru", "ağız sütü",
                "dondurucuya", "buzluğa", "tereyağı"]),
]

# V08: yukarıdaki kurallar VE malzemeler tür bulamazsa en son buna bakılır. Böylece burada
# yapılan ekleme, türü zaten bulunmuş tarifleri değiştirmez. Yine ilk eşleşen kazanır.
EXTRA_KEYWORDS = [
    # Aşağıdaki genel kelimelere takılıp yanlış türe düşecek olanlar
    ("pastry", ["halbur hurması", "fesleğenli galette", "yulaflı lavaş", "pişen lavaş", "beypazarı kurusu"]),
    ("dessert", ["yulaflı bar", "kuruyemiş bar", "elma topları"]),
    ("meze", ["yoğurtlaması"]),
    # Yemek değil, hazırlık: kurutma, salamura, peynir/yoğurt yapımı, toz baharat...
    ("basics", ["salamura", "salamurası", "zeytin yapımı", "zeytin tatlandırma", "tarhana", "tarhanası",
                "peynir yapımı", "peynir yapılışı", "krem peynir", "dilim peynir", "taze peynir",
                "köy peyniri", "beyaz peynir", "ev yapımı peynir", "peynir mayası", "lor çökelek",
                "çökelek yapımı", "mascarpone yapımı", "tereyağ", "yoğurt nasıl", "probiyotik yoğurt",
                "bebek yoğurdu", "pul biber", "çeşni", "boyası", "yufkası", "nar ekşisi",
                "koruk ekşisi", "sebze suyu", "badem unu", "file badem", "acı yağ", "sarımsaklı yağ",
                "konfi", "konfit", "chimmichurri", "dondurucuda", "musakkalık", "nasıl saklanır",
                "pul domates", "domates kabukları", "şirden", "tofu", "fındık kreması", "jöle", "jölesi",
                "kışlık şakşuka", "lütenitsa"]),
    ("drink", ["meyve suyu", "suyundan", "suyu", "konsantre", "konsantresi", "şurubu", "mocktail",
               "badem sütü", "fındık sütü", "böğürtlenli süt", "tarçınlı süte", "soğuk kahve", "şırası", "kvass",
               "sütlüshake", "kefir", "çay nasıl", "sübyesi", "karadut özü", "kompostosu"]),
    ("dessert", ["uyutma", "uyutması", "hurma topları", "hurma", "elmalı toplar", 
                 "muzlu toplar", "sağlıklı toplar", "sorbe", "galette", "cookie", "waffel", "krokan",
                 "samsıra", "nutellalı", "nutellotti", "pepeçura", "kisiel", "cocostar", "coco star",
                 "yoğurt bar", "yoğurt küpleri", "orman meyveli", "dolgulu bar", "fırında elma",
                 "pikolata", "hapısa", "labneli kayısı"]),
    ("breakfast", ["yulaf", "yulaflı", "chia", "kuymak", "mıhlama", "mıhlaması", "murtuğa", "akıtma",
                   "kahvaltı", "kahvaltıya", "kahvaltınızın", "kahvaltıların", "sütlü biber",
                   "sucuk tava", "kaşar eritme", "peynir sündürme", "yoğurt kasesi",
                   "soğanlı çökelek", "sürk", "cızlak"]),
    ("pastry", ["kömbe", "kete", "ketesi", "lavaş", "lavaşı", "kraker", "krakeri", "samosa", "galeta",
                "gevrek", "simidi", "tartolet", "kolaç", "sandwich", "lakror", "kruton",
                "krutonlar", "tuzlu rulo", "hamursuz", "çiziviç", "egg-roll"]),
    ("soup", ["ramen", "harire"]),
    ("salad", ["salad", "söğüş", "cacığı", "roka", "batırık", "bostana", "teretür"]),
    ("side", ["spaghetti", "cacio e pepe", "hingel", "hengel", "siron", "biberli aş"]),
    ("main", ["kokoreç", "kaburga", "mezgit", "midye tava", "dalak", "kuzu kol", "imam bayıldı",
              "kapuska", "curry", "tantuni", "çiğköfte", "soğanlama", "graten", "fasülye", "tirşik",
              "beşamelli", "şeyh mualla", "yağlaması", "iskenderimsi", "sinkonta", "löbiye"]),
    ("meze", ["acuka", "borani", "hibeş", "mutabbal", "manca", "mancası", "mamzana", "skordalia",
              "carpaccio", "soğan halkası", "tempura", "kuşkonmaz", "deniz börülcesi", "yoğurtlama",
              "peynir topları", "peynir topu", "peynir ağacı", "burrata", "köz biber",
              "kapya biber", "domatesli biber", "cevizli biber", "dolgulu biberler", "biber tatar",
              "kırmızı biber", "bhajileri", "sarımsak güveci", "balkabağı", "bal kabağı", "havuç",
              "sütlü havuç", "öcce", "bakla", "kerevizli", "yer elması", "domates", "peynirli sebze",
              "ot tabağı", "avokado kreması", "buyurdi"]),
    # Atıştırmalıklar
    ("meze", ["bardak mısır", "süt mısır", "kürdanda mısır", "mısır nasıl", "mısır patlaklı", "kavurga"]),
    ("dessert", ["bar", "barı", "barlar", "elma kurusu", "kiraz kurusu", "portakal kurusu",
                 "kuru erik", "kuru incir", "kuru meyve"]),
]

# Tat anlatan ifadeler türü belirlemez: "Acı Tatlı Soslu Tavuk" tatlı değil, ana yemek
_FLAVOR_RE = re.compile(
    r"(?<!\w)(?:acı[\s-]+tatlı|tatlı[\s-]+acı|tatlı[\s-]+ekşi|ekşi[\s-]+tatlı|ekşili[\s-]+tatlı"
    r"|tatlımsı|tatlı(?=[\s-]+patates))(?!\w)"
)

# Bir kelimenin sonuna gelebilecek ekler (çoğul, iyelik, -li/-lı)
_SUFFIX = r"(?:ı|i|u|ü|sı|si|su|sü|lar|ler|ları|leri|lı|li|lu|lü)?"
def _compile(table):
    return [
        (course, re.compile(r"(?<!\w)(?:" + "|".join(re.escape(k) for k in kws) + r")" + _SUFFIX
                            + r"(?!\w)"))
        for course, kws in table
    ]


_PATTERNS = _compile(COURSE_KEYWORDS)
_EXTRA_PATTERNS = _compile(EXTRA_KEYWORDS)


def course_of(text: str | None) -> str | None:
    if not text:
        return None
    text = _FLAVOR_RE.sub(" ", tr_lower(text))
    for course, pattern in _PATTERNS:
        if pattern.search(text):
            return course
    return None


# Başlıkta ipucu yoksa malzemelere bakılır (#7'de yazılan product_ids ve animal alanları)
SWEET = {"toz-seker", "pudra-sekeri", "esmer-seker", "kakao", "vanilin", "bitter-cikolata",
         "cikolata", "vanilya-sekeri", "krem-santi"}
DOUGH = {"yufka", "milfoy", "lavas", "baklava-yufkasi", "kuru-maya", "yas-maya"}
STARCH = {"pirinc", "makarna", "bulgur", "sehriye", "eriste", "kuskus"}


def course_from_ingredients(product_ids: list[str], animal: list[str]) -> str | None:
    ids = set(product_ids or [])
    if {"meat", "fish"} & set(animal or []):
        return "main"
    if ids & SWEET:
        return "dessert"
    if ids & DOUGH:
        return "pastry"
    if ids & STARCH:
        return "side"
    return None


def find_course(category: str | None, title: str | None,
                product_ids: list[str] | None = None,
                animal: list[str] | None = None) -> tuple[str | None, str]:
    """Kategori, başlık, malzemeler, en son EXTRA_KEYWORDS. (tür, nereden) döndürür."""
    course = course_of(category)
    if course:
        return course, "category"
    course = course_of(title)
    if course:
        return course, "title"
    course = course_from_ingredients(product_ids, animal)
    if course:
        return course, "ingredients"
    text = tr_lower(title or "")
    for course, pattern in _EXTRA_PATTERNS:
        if pattern.search(text):
            return course, "extra"
    return None, "none"


def main():
    load_dotenv()
    db = MongoClient(os.getenv("MONGO_URI"), tz_aware=True)[os.getenv("DB_ADI", "dolap_app")]
    recipes = db["recipes"]

    updates, by_course, by_source, unknown_titles = [], Counter(), Counter(), []
    fields = {"title": 1, "category": 1, "product_ids": 1, "animal": 1}
    for r in recipes.find({}, fields):
        course, source = find_course(r.get("category"), r.get("title"),
                                     r.get("product_ids"), r.get("animal"))
        by_course[course] += 1
        by_source[source] += 1
        if course is None:
            unknown_titles.append(r.get("title", ""))
        updates.append(UpdateOne({"_id": r["_id"]}, {"$set": {"course": course}}))
    if not updates:
        raise SystemExit("Hiç tarif yok. Önce scrape_recipes.py'yi çalıştır.")
    recipes.bulk_write(updates)
    recipes.create_index("course")

    total = len(updates)
    print(f"{total} tarife tür yazıldı.\n")
    for course_id, label in COURSES.items():
        print(f"  {label:20} {by_course[course_id]:5}")
    print(f"  {'(bulunamadı)':20} {by_course[None]:5}  (%{100 * by_course[None] / total:.0f})")
    print(f"\nKategoriden: {by_source['category']}, başlıktan: {by_source['title']}, "
          f"malzemelerden: {by_source['ingredients']}, ek listeden: {by_source['extra']}")
    if unknown_titles:
        print("\nTürü bulunamayan tariflerden örnekler:")
        for title in sorted(unknown_titles)[:40]:
            print(f"  {title}")


if __name__ == "__main__":
    main()