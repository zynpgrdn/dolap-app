"""Çekilen tariflerdeki malzemelerden ürün kataloğunu oluşturur.

1) Her tarifin malzeme satırlarını ürün adlarına çevirir (recipes.ingredient_names)
2) Her adın kaç tarifte geçtiğini sayar
3) En az MIN_RECIPES tarifte geçen adları ürün yapar, kategorisini/alerjenini kurallarla bulur
4) `products` koleksiyonunu baştan yazar ve ingredient_report.csv'ye rapor çıkarır

Kuralları veya ALIASES'ı (text_utils.py) değiştirince tekrar çalıştırman yeterli.
"""
import csv
import os
import re
from collections import Counter

from dotenv import load_dotenv
from pymongo import MongoClient, ReplaceOne, UpdateOne

from text_utils import (ALIASES, ingredient_names, is_optional, resolve, section_header,
                        slugify, tr_lower)

MIN_RECIPES = 2      # bir ad en az bu kadar tarifte geçerse ürün olur (#9: 15 → 5, sonra 2)
FEATURED_MIN = 5     # bu kadar tarifte geçen ürünler kategori sayfalarında görünür ("featured");
                     # daha nadir olanlar sadece aramada çıkar

# (id, ad, ebeveyn, emoji, sıra, saklama, varsayılan gün, kategoriden gelen alerjen/hayvansal)
CATEGORIES = [
    ("meat", "Et & Tavuk", None, "🍗", 1, "fresh", 2, [], ["meat"]),
    ("chicken", "Tavuk", "meat", "", 0, "fresh", 2, [], ["meat"]),
    ("red-meat", "Kırmızı Et", "meat", "", 0, "fresh", 2, [], ["meat"]),
    ("seafood", "Balık & Deniz Ürünleri", None, "🐟", 2, "fresh", 1, ["fish"], ["fish"]),
    ("dairy", "Süt Ürünleri", None, "🥛", 3, "packaged", 4, ["lactose"], ["dairy"]),
    ("cheese", "Peynir", "dairy", "", 0, "packaged", 7, ["lactose"], ["dairy"]),
    # Süt Ürünleri altında görünür ama laktoz/hayvansal sayılmaz
    ("plant-milk", "Bitki sütü", "dairy", "", 0, "packaged", 5, [], []),
    ("breakfast", "Kahvaltılık", None, "🍳", 4, "packaged", 14, [], []),
    ("vegetables", "Sebze", None, "🥕", 5, "fresh", 5, [], []),
    ("greens", "Yeşillik", "vegetables", "", 0, "fresh", 4, [], []),
    ("fruits", "Meyve", None, "🍎", 6, "fresh", 7, [], []),
    ("grains", "Bakliyat & Tahıl", None, "🌾", 7, "packaged", 180, [], []),
    ("bakery", "Ekmek & Hamur", None, "🍞", 8, "packaged", 4, ["gluten"], []),
    ("nuts", "Kuruyemiş", None, "🥜", 9, "packaged", 90, [], []),
    ("oils", "Yağlar", None, "🫒", 10, "packaged", 180, [], []),
    ("spices", "Baharatlar", None, "🌶️", 11, "packaged", 365, [], []),
    ("sauces", "Sos & Salça", None, "🥫", 12, "packaged", 30, [], []),
    ("baking", "Pastacılık", None, "🧁", 13, "packaged", 180, [], []),
    ("other", "Diğer", None, "🧺", 14, "packaged", 7, [], []),
    ("basics", "Temel", None, "", 99, "packaged", None, [], []),
]

# Ürün adında geçen anahtar kelime -> kategori. En uzun eşleşen kazanır
# ("kuru nane" > "nane", "bal kabağı" > "bal", "domates salçası" > "domates").
CATEGORY_KEYWORDS = {
    "chicken": ["tavuk", "piliç", "hindi", "kanat", "göğüs", "kemiksiz but", "kalçalı but"],
    "red-meat": ["kıyma", "dana", "kuzu", "et", "kuşbaşı", "biftek", "bonfile", "antrikot",
                 "sucuk", "pastırma", "salam", "sosis", "et suyu", "pirzola", "ciğer", "işkembe",
                 "çöp şiş", "kemik suyu"],
    "seafood": ["balık", "somon", "hamsi", "levrek", "çipura", "karides", "midye", "kalamar",
                "ahtapot", "ton balığı", "uskumru", "palamut", "alabalık", "istavrit", "çipura",
                "sardalya", "lüfer"],
    "cheese": ["peynir", "peyniri", "kaşar", "lor", "mozzarella", "parmesan", "cheddar", "labne",
               "mascarpone", "quark", "çökelek", "philadelphia", "frischkäse", "ricotta",
               "creme fraîche", "schmand"],
    "dairy": ["süt", "yoğurt", "tereyağı", "krema", "kaymak", "ayran", "süt tozu", "süzme yoğurt",
              "kefir"],
    # Bitki sütleri katalogda Süt Ürünleri altında ama laktoz/hayvansal sayılmaz.
    # Uzun eşleşme "süt"ü yener.
    "plant-milk": ["badem sütü", "soya sütü", "yulaf sütü", "pirinç sütü", "hindistan cevizi sütü",
                   "fındık sütü"],
    "other": ["soya kıyması", "soya eti"],
    "breakfast": ["yumurta", "zeytin", "bal", "reçel", "pekmez", "çikolata kreması", "kahve",
                  "nutella", "lotus kreması", "marmelat", "nescafe", "espresso", "granola"],
    "greens": ["maydanoz", "dereotu", "roka", "marul", "nane", "taze nane", "yeşil soğan",
               "fesleğen", "reyhan", "tere", "semizotu", "kişniş", "kıvırcık", "frenk soğanı",
               "çiriş otu", "deniz börülcesi"],
    "vegetables": ["soğan", "sarımsak", "domates", "biber", "patates", "havuç", "patlıcan",
                   "kabak", "bal kabağı", "mantar", "salatalık", "ıspanak", "pırasa", "lahana",
                   "karnabahar", "brokoli", "bezelye", "fasulye", "taze fasulye", "bamya",
                   "kereviz", "turp", "pancar", "mısır", "enginar", "kapya biber", "salatalık turşusu",
                   "biberi", "mantarı", "asma yaprağı", "pazı", "yer elması", "karalahana",
                   "börülce", "acur", "kuşkonmaz", "brüksel lahanası", "bostan patlıcanı", "girit kabağı",
                   "bakla", "çarliston", "piyazlık"],
    "fruits": ["limon", "elma", "muz", "portakal", "çilek", "armut", "üzüm", "nar", "ayva",
               "kivi", "ananas", "şeftali", "kiraz", "vişne", "kayısı", "mandalina", "avokado",
               "limon suyu", "portakal suyu", "limon kabuğu", "hurma", "yaban mersini",
               "erik", "eriği", "frambuaz", "orman meyvesi", "nektarin", "kestane",
               "ahududu", "böğürtlen", "karpuz", "kavun", "çağla", "mango", "karadut", "kızılcık", "incir",
               "frenk üzümü", "dut", "kırmızı meyve", "meyveler", "kuşburnu"],
    "grains": ["un", "buğday unu", "pirinç", "bulgur", "makarna", "şehriye", "irmik", "mercimek",
               "nohut", "kuru fasulye", "barbunya", "yulaf", "nişasta", "mısır unu", "galeta unu",
               "erişte", "kuskus", "kinoa", "mısır nişastası", "pirinç unu", "buğday", "yarma",
               "karabuğday", "tarhana", "siyez", "dövme", "mantı", "spagetti", "noodle", "çin makarnası",
               "meksika fasulyesi", "leblebi"],
    "bakery": ["ekmek", "yufka", "lavaş", "bazlama", "milföy", "pide", "tortilla", "ekmek içi",
               "baklava yufkası", "kadayıf", "kuru ekmek", "güllaç yaprağı", "simit", "wasa", "baget"],
    "nuts": ["ceviz", "badem", "fındık", "fıstık", "yer fıstığı", "antep fıstığı", "susam",
             "kaju", "kuru üzüm", "kuru kayısı", "hindistan cevizi", "çam fıstığı", "kuru incir",
             "kuş üzümü", "tohumu", "keten tohumu", "chia tohumu", "haşhaş", "çekirdek",
             "ay çekirdeği", "chia", "kuru meyve", "dolma fıstığı"],
    "oils": ["yağ", "yağı", "sıvı yağ", "zeytinyağı", "zeytin yağı", "margarin"],
    "spices": ["karabiber", "pul biber", "toz biber", "kimyon", "kekik", "kuru nane", "tarçın",
               "zerdeçal", "sumak", "yenibahar", "karanfil", "zencefil", "köri", "isot", "defne",
               "defne yaprağı", "muskat", "çörek otu", "baharat", "vegeta", "sebze tozu",
               "mahlep", "biberiye", "sebze çeşnisi", "kakule", "rezene", "köfte baharatı",
               "baharatı", "safran", "paprika", "çeşni", "anason", "zahter", "damla sakızı"],
    "sauces": ["salça", "salçası", "domates salçası", "biber salçası", "ketçap", "mayonez",
               "hardal", "sirke", "nar ekşisi", "soya sosu", "sos", "sosu", "tahin",
               "domates püresi", "bulyon", "turşu", "turşusu", "kapari", "kornişon", "acuka"],
    "baking": ["şeker", "toz şeker", "pudra şekeri", "esmer şeker", "kabartma tozu", "vanilin",
               "kakao", "maya", "kuru maya", "yaş maya", "çikolata", "bitter çikolata",
               "jelatin", "karbonat", "bisküvi", "kek", "krem şanti", "vanilya şekeri",
               "puding tozu", "gıda boyası", "pasta kreması", "dondurma", "puding", "agar agar",
               "pasta süsü", "şekerleme", "sahnesteif", "petibör", "kedi dili", "pastacı kreması", "kemalpaşa"],
    "basics": ["tuz", "su"],
}

# Ürün adında geçen kelime -> alerjen / hayvansal (kategoriden gelenlere eklenir)
ALLERGEN_KEYWORDS = {
    "gluten": ["un", "buğday", "bulgur", "makarna", "şehriye", "irmik", "erişte", "yulaf",
               "galeta", "bisküvi", "kuskus", "arpa", "çavdar", "soya sosu", "kadayıf", "kek",
               "tarhana", "lotus kreması", "spagetti", "noodle", "mantı", "yarma", "petibör",
               "kedi dili", "lazanya", "penne", "fettuccine", "tagliatelle", "ravioli", "tortellini",
               "yufka", "milföy", "ekmek", "lavaş", "pide", "simit", "kraker", "gofret", "bazlama",
               "tortilla", "kruton", "grissini", "dövme", "kemalpaşa", "siyez", "firik", "frik"],
    "lactose": ["süt", "peynir", "peyniri", "kaymak", "krema", "tereyağı", "yoğurt", "krem şanti",
                "dondurma", "nutella", "tarhana", "sütlü", "kefir", "puding", "labne", "lor", "çökelek",
                "ayran", "beşamel", "muhallebi", "mascarpone", "mozzarella", "cheddar", "parmesan",
                "beyaz çikolata", "kemalpaşa"],
    "egg": ["yumurta", "mayonez", "kedi dili", "kemalpaşa"],
    "shellfish": ["karides", "midye", "kalamar", "ahtapot", "yengeç"],
    "peanut": ["yer fıstığı", "fıstık ezmesi"],
    "almond": ["badem"],
    "hazelnut": ["fındık", "çikolata kreması", "nutella"],
    "walnut": ["ceviz"],
    "sesame": ["susam", "tahin"],
    "soy": ["soya"],
}
ANIMAL_KEYWORDS = {
    "egg": ["yumurta", "mayonez", "kedi dili", "kemalpaşa"],
    "honey": ["bal"],
    "dairy": ["süt", "peynir", "tereyağı", "yoğurt", "krema", "kaymak", "dondurma", "nutella",
              "tarhana", "krem şanti", "sütlü", "kefir", "puding", "labne", "lor", "çökelek", "ayran", "beşamel",
              "muhallebi", "mascarpone", "mozzarella", "cheddar", "parmesan", "beyaz çikolata", "kemalpaşa"],
    # Kategorisi et/balık olmayan bileşik adlar için ("tavuk bulyon" -> Sos & Salça kategorisinde)
    "meat": ["jelatin", "et suyu", "tavuk suyu", "kemik suyu", "tavuk", "piliç", "hindi", "et",
             "dana", "kuzu", "kıyma", "sucuk", "salam", "sosis", "pastırma", "jambon", "bacon",
             "kavurma", "ciğer", "et bulyon", "tavuk bulyon", "mantı",
             # tek başına "bulyon" çoğunlukla et/tavuk bulyonudur; sebze bulyonu aşağıda istisna
             "bulyon"],
    "fish": ["balık", "yengeç", "karides", "midye", "kalamar", "ahtapot", "ançüez", "hamsi",
             "ton balığı", "somon", "havyar", "istiridye", "surimi", "lakerda"],
}
# Bu ifadeler sadece yanındaki etiket aranırken addan silinir (yanlış eşleşmeyi önler).
# Örn. "badem sütü" laktoz/süt ürünü değildir ama badem alerjeni taşır.
_PLANT_MILKS = ["hindistan cevizi sütü", "badem sütü", "soya sütü", "yulaf sütü", "pirinç sütü",
                "fındık sütü"]
NOT_ALLERGEN = {
    "gluten": ["mısır unu", "pirinç unu", "nohut unu", "karabuğday unu", "hindistan cevizi unu",
               "badem unu", "fındık unu"],
    "lactose": _PLANT_MILKS + ["hindistan cevizi kreması", "hindistan cevizi yoğurdu"],
    "dairy": _PLANT_MILKS + ["hindistan cevizi kreması", "hindistan cevizi yoğurdu"],
    "walnut": ["hindistan cevizi"],
    "peanut": ["çam fıstığı", "antep fıstığı"],
    "honey": ["bal kabağı"],
    "meat": ["soya eti", "soya kıyması", "hindistan cevizi eti", "vegan", "bitkisel",
             "sebze bulyon", "mantar bulyon"],
}

# Ürüne özel gün / saklama (kategorinin varsayılanını ezer)
OVERRIDES = {
    "yumurta": {"shelf_life_days": 21, "storage": "fresh"},
    "tereyağı": {"shelf_life_days": 30},
    "ekmek": {"shelf_life_days": 3, "storage": "fresh"},
    "soğan": {"shelf_life_days": 21},
    "sarımsak": {"shelf_life_days": 21},
    "patates": {"shelf_life_days": 21},
    "havuç": {"shelf_life_days": 14},
    "limon": {"shelf_life_days": 14},
    "sucuk": {"shelf_life_days": 7, "storage": "packaged"},
    "bal": {"shelf_life_days": 365},
    "zeytin": {"shelf_life_days": 14},
    "süt": {"shelf_life_days": 3},
    "domates salçası": {"shelf_life_days": 14},
    "ton balığı": {"shelf_life_days": 2, "storage": "packaged"},
}
# Ürün olmasını istemediğiniz adlar (rapora bakıp ekleyin)
IGNORE = {
    # Haşlama suyu ürün değil, makarnayı haşlarken zaten oluşur
    "makarnanın suyu", "makarna suyu", "makarnanın haşlama suyu", "makarnanın haşlama suyundan",
    # #15 görsel raporunda bulunan çöp adlar
    "aldı", "alternatif olarak", "alır", "ama", "arası su", "arası un", "ayarına göre değişir", "ayırdığımız yumurta sarısı", "bardaktan", "beklemiş", "bende yoktu", "beyaz kısmı", "beyaz kısımları", "beyazı dışına", "beyazı", "beyazı hamura", "beyazı içine", "birlikte", "cm", "de", "dilerseniz", "dilimler halinde kesilmiş", "dörde bölünmüş", "dı", "en son", "ergen", "eritin", "evde hangisi varsa", "fark etmez", "farketmez", "gece önce", "geceden suda bekletelim", "gelirse", "göce", "hali", "hangisini tercih ederseniz", "haşlama suyuna", "haşlanıp tiftiklenmiş", "kabuksuz", "kabuğunun", "kalan sos", "karıştır", "karışımı", "kağıt", "kemikli", "kemiksiz", "kesilmiş", "kişilik", "kısımla", "limonun", "lık", "malatya deyişiyle adı samut", "net", "nin sarısı", "not", "olması şart", "ortadan", "parçalı", "rendelenip", "rendenin tarafıyla", "reçeli", "robottan geçirilmiş", "robottan", "rondoda", "saat", "sarımsaklı", "sarısı içine akı dışına", "sb", "sekilde", "soğanın yarısı", "suda bekletilmiş", "sulu yerinden", "tavuğu haşlarken", "tekli paketlerden", "toz haline getirilmiş", "tuzlu", "tülbent", "un aldı", "un dikkatli", "un kullanın", "un yinede", "unun kalitesine", "vs", "yapın", "yarı yarıya", "yarısı", "yarısını esmer", "yağ", "yerine", "yeşil kısımları", "yinede", "yk", "yoksa yerine", "çeşit", "çekirdeği alınmış", "çıktı", "üzerinde yazan", "üzerini", "ikisinin karışımı", "ila", "ilave edin", "inin sarısı üstüne", "instant", "ise", "içinde ufalayarak harca", "içindeki", "şart degil", "çubuk", "çilekli", "fıstıklı", "orman meyveli", "bardağı", "bardağım", "buzdolabından", "domatesin", "hamurun", "her kavanoza", "kulanın", "sapları", "sapı", "sarı üstüne", "sarısı içine", "servis esnasında", "suda açılmış", "susuz yerinden", "sıfır kapak", "yaprakları", "yaprakları dahil", "şekilde koyun", "yemek tabağı", "ay", "cam", "dakika", "damla", "dikdörtgen", "halka", "katı", "keskin", "kızıl", "mor", "pembe", "pipet", "sahne", "suda", "yapraklı", "çeşni", "çiçek", "boyun", "göbek", "rende", "mayana", "tuzlu suda", "kırmızı toz", "ndan şeker", "su un", "su şeker", "su su", "su süt", "türk su", "un ben", "un siz", "l su", "l yumurta", "kurusu", "kurutulmuş", "ayıralım", "ayırıyoruz", "doğrayalım", "ekleyeceğiz", "ekliyoruz", "koyalım", "dilimliyoruz", "kullandığım", "kullanıldı", "yoğururken", "çay kaşığının ucuyla", "wasa", "düğü", "başladığımız tavuğun suyu", "teremyağ gurme", "tuzsuz etimek", "varsa cajun", "hindi füme", "pasta tabanı", "parmak su", "parmak un", "parmak toz şeker", "hafif su", "miktar su", "yarı su", "çok su", "çok tuz", "azıcık tuz", "cimdik tuz", "karabiber tuz", "tuz karabiber", "tuz karabiber pul biber", "kaşığı tuz", "çay karabiber", "çok karabiber", "çok kimyon", "daha şeker", "eksik un", "eksik şeker", "eksik toz şeker", "eksik sıvı yağ", "bol su", "bolca su", "kıvamına göre un", "su bardağının", "çay bardağının yarısı su",
    "acı istiyorsanız acı kulanın", "acı tatlı", "acı tatlı karışık", "acısız",
          "malzemeler", "hamuru", "sosu", "üzeri", "süslemek", "servis", "isteğe", "tarif",
          "glutensiz", "sütlü", "sarısı", "kabuğu", "kavrulmuş", "kuru", "acı", "sarı",
          "kırmızı", "yeşil", "file", "konserve", "meyve", "olarak", "taze", "varsa", "yoksa",
          "ben", "çay bardağından", "kabukları", "dondurulmuş", "karışık", "ayrılacak",
          "bitter", "ortalama", "sade", "daha", "olacak", "eklenecek", "kullanılacak",
          "ucu", "garnitür", "baharatlar", "toz", "tatlı", "suyu", "beyaz", "tam", "tuzsuz",
          "yaprak", "en", "çok", "ölçü", "içine", "ayrıca", "yani", "kare", "lik", "dal", "minik",
          "klasik", "yemeklik", "eksik", "kesin", "kullanın", "koyun", "olarak koyun", "sarılar",
          "sarıları", "sarısı dışına", "sarısı üstüne", "tanesinin sarısı", "parmak", "kurumaya",
          "yaşmaya", "bardakla", "benmari usulü", "e bölünmüş", "konserve garnitür", "yeşil kısmı",
          "istenilen baharatlar", "çorba kaşığı", "te", "hafif", "sivri", "başına", "olanlardan",
          "dikkatli", "kakaolu", "akı içine sarısı", "akı içine sarısı dışına",
          "beyazı içine sarısı", "inin sarısı sürülecek", "sarısı ayrılacak", "ele yapışmayan hamur",
          "hamur", "renkli şekerlemeler", "pasta süsleri", "arzu edilirse", "ben konserve",
          "benimki", "olalım", "yeterli", "çay kaşığının ucu", "azar azar", "arası", "tamamen",
          "buzluktan", "siyah", "dan", "akı içine", "su bardağında", "pul", "kullanacağız"}

# Genel adlar ürün değil, kategoriye bağlanır: tarif "tavuk" diyorsa dolaptaki
# herhangi bir tavuk ürünü (göğüs, but...) karşılar. recipes.product_ids'e kategori id'si yazılır.
GENERIC_GROUPS = {
    "tavuk": "chicken", "tavuk eti": "chicken", "piliç": "chicken",
    "et": "red-meat", "kırmızı et": "red-meat", "dana eti": "red-meat", "dana": "red-meat",
    "kuzu eti": "red-meat", "kuzu": "red-meat",
    "dana antrikot": "red-meat", "biftek": "red-meat", "kavurma": "red-meat",
    "but": "chicken",
    "balık": "seafood",
    "peynir": "cheese",
    "yeşillik": "greens",
}


_SOFTEN = {"k": "ğ", "p": "b", "ç": "c", "t": "d"}
_SUFFIX = r"(?:ı|i|u|ü|sı|si|su|sü|lar|ler|ları|leri)?"


def _has(name: str, kw: str) -> bool:
    """kw adın içinde tek kelime olarak (ekli hali dahil) geçiyor mu?
    "ekmek" -> "hamburger ekmeği", "hurma" -> "medine hurması", "un" -> "siyez unu"."""
    forms = [re.escape(kw)]
    if kw[-1] in _SOFTEN:   # ünsüz yumuşaması: ekmek -> ekmeğ(i)
        forms.append(re.escape(kw[:-1] + _SOFTEN[kw[-1]]))
    pattern = rf"(?<!\w)(?:{'|'.join(forms)}){_SUFFIX}(?!\w)"
    return re.search(pattern, name) is not None


def find_category(name: str) -> str:
    best, best_len = "other", 0
    for cat, kws in CATEGORY_KEYWORDS.items():
        for kw in kws:
            if len(kw) > best_len and _has(name, kw):
                best, best_len = cat, len(kw)
    return best


def find_tags(name: str, table: dict) -> set:
    tags = set()
    for tag, kws in table.items():
        clean = name
        for phrase in NOT_ALLERGEN.get(tag, []):
            clean = clean.replace(phrase, " ")
        if any(_has(clean, kw) for kw in kws):
            tags.add(tag)
    return tags


CATS = {c[0]: c for c in CATEGORIES}


def classify(name: str) -> tuple[str, list[str], list[str]]:
    """Bir malzeme adının kategorisini, alerjenlerini ve hayvansal etiketlerini bulur."""
    cat_id = find_category(name)
    cat_allergens, cat_animal = CATS[cat_id][7], CATS[cat_id][8]
    allergens = sorted(set(cat_allergens) | find_tags(name, ALLERGEN_KEYWORDS))
    animal = sorted(set(cat_animal) | find_tags(name, ANIMAL_KEYWORDS))
    return cat_id, allergens, animal


def diet_of(animal: set) -> str:
    """Tarifi yiyebilecek en kısıtlı beslenme: vegan ⊂ vegetarian ⊂ none."""
    if animal & {"meat", "fish"}:
        return "none"
    if animal:
        return "vegetarian"
    return "vegan"

# Okunuşu aynı olan adları birleştirmek için ("cherry domates" = "çeri domates")
_SOUND = str.maketrans("çşğıöüâîû", "csgiouaiu")


def sound_key(name: str) -> str:
    """Adı okunuş anahtarına çevirir: "cherry domates" ve "çeri domates" -> "ceri domates"."""
    s = tr_lower(name).translate(_SOUND)
    for a, b in (("ch", "c"), ("sh", "s"), ("w", "v"), ("x", "ks"), ("q", "k")):
        s = s.replace(a, b)
    s = re.sub(r"(.)\1+", r"\1", s)   # çift harfler teke: cherry -> chery
    s = re.sub(r"y\b", "i", s)        # kelime sonundaki y: cheri
    return s


_POSSESSIVE = ("sı", "si", "su", "sü", "ı", "i", "u", "ü")
_SOFTENED = {"ğ": "k", "b": "p", "c": "ç", "d": "t"}   # kabağı -> kabak, kabuğu -> kabuk


def without_possessive(name: str) -> list[str]:
    """Son kelimedeki iyelik ekini atıp olası kök adları verir.

    "çeri domatesi" -> [..., "çeri domates"], "biber salçası" -> ["biber salça", ...],
    "portakal kabuğu" -> [..., "portakal kabuk"]. Hangisinin gerçekten ürün olduğuna
    çağıran karar verir (sadece var olan bir adla birleştirilir).
    """
    head, _, last = name.rpartition(" ")
    out = []
    for suf in _POSSESSIVE:
        if last.endswith(suf) and len(last) - len(suf) >= 2:
            base = last[: -len(suf)]
            for b in (base, base[:-1] + _SOFTENED[base[-1]]) if base[-1] in _SOFTENED else (base,):
                out.append(f"{head} {b}" if head else b)
    return out

def build_catalog(counts: Counter, merged_of: dict | None = None) -> list[dict]:
    """merged_of: ürün adı -> ona birleştirilen yazılışlar ("çeri domates" -> ["cherry domates",
    "çeri domatesi"]). Bunlar arama terimi olur, asistan ve katalog araması da bulur."""
    merged_of = merged_of or {}
    cats = CATS
    docs = []
    for id_, name, parent, emoji, order, storage, days, allergens, animal in CATEGORIES:
        top = parent or id_
        docs.append({
            "_id": id_, "name": name, "parent": parent, "selectable": False,
            "emoji": emoji, "order": order, "hidden": id_ == "basics",
            "category": top, "group": None, "storage": storage,
            "allergens": allergens, "animal": animal, "always_available": False,
            "shelf_life_days": None, "synonyms": [], "search_terms": [tr_lower(name)],
        })

    aliases_of = {}
    for alias, target in ALIASES.items():
        aliases_of.setdefault(target, []).append(alias)

    # Farklı yazılıp aynı id'ye düşen adları birleştir ("çimdik tuz" / "cimdik tuz").
    # En sık geçen yazım ürün adı olur, diğerleri arama terimi olarak kalır.
    by_slug = {}
    for name, count in counts.most_common():
        if name in IGNORE or name in GENERIC_GROUPS:
            continue
        entry = by_slug.setdefault(slugify(name), {"name": name, "count": 0, "variants": []})
        entry["count"] += count
        if name != entry["name"]:
            entry["variants"].append(name)

    for entry in by_slug.values():
        name, count = entry["name"], entry["count"]
        if count < MIN_RECIPES:
            continue
        cat_id, allergens, animal = classify(name)
        _, cat_name, parent, _, _, storage, days, _, _ = cats[cat_id]
        doc = {
            "_id": slugify(name),
            "name": display_name(name),
            "parent": cat_id,
            "selectable": True,
            "category": parent or cat_id,
            "group": cat_name if parent else None,
            "storage": storage,
            "shelf_life_days": days,
            "allergens": allergens,
            "animal": animal,
            "always_available": cat_id == "basics",
            "synonyms": aliases_of.get(name, []) + entry["variants"] + merged_of.get(name, []),
            "search_terms": [name, *aliases_of.get(name, []), *entry["variants"],
                             *merged_of.get(name, [])],
            "recipe_count": count,
            "featured": count >= FEATURED_MIN,
        }
        doc.update(OVERRIDES.get(name, {}))
        docs.append(doc)
    return docs


def display_name(name: str) -> str:
    first = {"i": "İ", "ı": "I"}.get(name[0], name[0].upper())
    return first + name[1:]


def main():
    load_dotenv()
    db = MongoClient(os.getenv("MONGO_URI"), tz_aware=True)[os.getenv("DB_ADI", "dolap_app")]
    recipes, products = db["recipes"], db["products"]

    # 1. tur: satırlardan adları çıkar ve say; isteğe bağlı satırları işaretle
    per_recipe = {}
    for r in recipes.find({}, {"raw_ingredients": 1}):
        names, optional, section_optional = [], set(), False
        for line in r["raw_ingredients"]:
            header = section_header(line)
            if header is not None:           # "Üzeri için:" -> altındakiler isteğe bağlı
                section_optional = header
                continue
            opt = section_optional or is_optional(line)
            for n in ingredient_names(line):
                if n not in names:
                    names.append(n)
                    if opt:
                        optional.add(n)
                elif not opt:
                    optional.discard(n)      # bir yerde zorunluysa zorunludur
        per_recipe[r["_id"]] = (names, optional)
    if not per_recipe:
        raise SystemExit("Hiç tarif yok. Önce scrape_recipes.py'yi çalıştır.")
    first = Counter(n for names, _ in per_recipe.values() for n in names)


    # 1b. tur: okunuşu aynı adları birleştir, daha çok tarifte geçen yazılış kalır
    # ("cherry domates" + "çeri domates" -> "çeri domates"). Elle ALIASES gerekmez.
    groups: dict[str, list[str]] = {}
    for n in first:
        groups.setdefault(sound_key(n), []).append(n)
    merge = {}
    for variants in groups.values():
        if len(variants) > 1:
            keep = max(variants, key=lambda v: (first[v], -len(v)))
            for v in variants:
                if v != keep:
                    merge[v] = keep
    # Ekli ve eksiz yazılış birleşir: "çeri domatesi" + "çeri domates", "kırmızı biberi" +
    # "kırmızı biber". Daha çok tarifte geçen kalır ("biber salçası" kalır, "biber salça" ona bağlanır).
    # Sadece iki yazılış da tariflerde geçiyorsa birleştirilir.
    total = Counter()
    for n, c in first.items():
        total[merge.get(n, n)] += c
    suffix_merge = {}
    for n in total:
        base = next((b for b in without_possessive(n) if b in total and b not in IGNORE), None)
        if base:
            loser, winner = (base, n) if total[n] > total[base] else (n, base)
            suffix_merge[loser] = winner
    for n in first:
        target, seen = merge.get(n, n), set()
        while target in suffix_merge and target not in seen:   # zincir
            seen.add(target)
            target = suffix_merge[target]
        if target != n:
            merge[n] = target
    if merge:
        for rid, (names, optional) in per_recipe.items():
            new_names, new_optional = [], set()
            for n in names:
                m = merge.get(n, n)
                if m not in new_names:
                    new_names.append(m)
                    if n in optional:
                        new_optional.add(m)
                elif n not in optional:
                    new_optional.discard(m)   # bir yazılışı zorunluysa zorunludur
            per_recipe[rid] = (new_names, new_optional)
        first = Counter(n for names, _ in per_recipe.values() for n in names)
        with open("birlesen_adlar.csv", "w", newline="", encoding="utf-8-sig") as f:
            w = csv.writer(f, delimiter=";")
            w.writerow(["yazilis", "birlestigi_ad"])
            for v, keep in sorted(merge.items(), key=lambda x: x[1]):
                w.writerow([v, keep])
    print(f"Okunuşu aynı olduğu için birleştirilen ad: {len(merge)} (birlesen_adlar.csv)")

    # 2. tur: nadir adların içindeki popüler ürünü bul
    # ("tereyağı parçaları" -> "tereyağı", "erken hasat sızma zeytinyağı" -> "zeytinyağı")
    known = sorted((n for n, c in first.items() if c >= FEATURED_MIN and n not in IGNORE),
                   key=len, reverse=True)
    counts, resolved_by_recipe = Counter(), {}
    for rid, (names, optional) in per_recipe.items():
        resolved, resolved_optional = [], set()
        for n in names:
            for x in resolve(n, known):
                if x in IGNORE:
                    continue
                if x not in resolved:
                    resolved.append(x)
                    if n in optional:
                        resolved_optional.add(x)
                elif n not in optional:
                    resolved_optional.discard(x)
        counts.update(resolved)
        resolved_by_recipe[rid] = (resolved, resolved_optional)

    merged_of = {}
    for v, keep in merge.items():
        merged_of.setdefault(keep, []).append(v)
    docs = build_catalog(counts, merged_of)
    # Önce silip sonra yazmak yerine: yeni ürünler üzerine yazılır (yoksa eklenir),
    # eskiler ancak hepsi yazıldıktan sonra silinir. Arada bağlantı koparsa katalog
    # boş kalmaz; eski ve yeni ürünler karışık durur, betik tekrar çalışınca düzelir.
    products.bulk_write([ReplaceOne({"_id": d["_id"]}, d, upsert=True) for d in docs], ordered=False)
    removed = products.delete_many({"_id": {"$nin": [d["_id"] for d in docs]}}).deleted_count
    if removed:
        print(f"Artık kullanılmayan {removed} ürün silindi.")
    products.create_index("parent")
    products.create_index("search_terms")

    # 3. tur: her tarife ürün id'leri, alerjen, hayvansal içerik ve diyet (#7)
    # İsteğe bağlı malzemeler ayrı tutulur: dolapta olmaları gerekmez, ama alerjen ve
    # diyet hesabına (güvenlik için) dahildir.
    by_id = {d["_id"]: d for d in docs if d["selectable"]}
    updates, diets, fully, optional_total = [], Counter(), 0, 0
    for rid, (names, optional) in resolved_by_recipe.items():
        required_ids, optional_ids, unmatched, optional_unmatched = [], [], [], []
        allergens, animal = set(), set()
        for n in names:
            is_opt = n in optional
            optional_total += is_opt
            group = GENERIC_GROUPS.get(n)
            p = by_id.get(slugify(n))
            if group:
                # Genel ad: kategoriye bağla ("tavuk" → chicken)
                (optional_ids if is_opt else required_ids).append(group)
                _, a, an = classify(n)
                allergens |= set(a) | set(CATS[group][7])
                animal |= set(an) | set(CATS[group][8])
            elif p:
                (optional_ids if is_opt else required_ids).append(p["_id"])
                allergens |= set(p["allergens"])
                animal |= set(p["animal"])
            else:
                # Katalogda olmayan malzeme: alerjen/hayvansal bilgisi yine adından çıkarılır
                (optional_unmatched if is_opt else unmatched).append(n)
                _, a, an = classify(n)
                allergens |= set(a)
                animal |= set(an)
        # "tavuk" ve "tavuk eti" ikisi de chicken'a bağlanır: aynı id bir kez sayılsın.
        # Zorunluda olan id isteğe bağlılardan da çıkarılır.
        required_ids = list(dict.fromkeys(required_ids))
        optional_ids = [i for i in dict.fromkeys(optional_ids) if i not in required_ids]
        diet = diet_of(animal)
        diets[diet] += 1
        fully += not unmatched
        updates.append(UpdateOne({"_id": rid}, {"$set": {
            "ingredient_names": names,
            "product_ids": required_ids,
            "optional_product_ids": optional_ids,
            "unmatched_names": unmatched,
            "optional_unmatched_names": optional_unmatched,
            "fully_matched": not unmatched,
            "allergens": sorted(allergens),
            "animal": sorted(animal),
            "diet": diet,
        }}))
    recipes.bulk_write(updates)
    recipes.create_index("product_ids")
    recipes.create_index("diet")

    with open("ingredient_report.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(["ad", "tarif_sayisi", "urun_mu", "kategori", "alerjenler"])
        for name, count in counts.most_common():
            is_product = count >= MIN_RECIPES and name not in IGNORE
            w.writerow([name, count, "evet" if is_product else "",
                        find_category(name) if is_product else "",
                        ",".join(sorted(find_tags(name, ALLERGEN_KEYWORDS))) if is_product else ""])

    items = [d for d in docs if d["selectable"]]
    featured = [d for d in items if d.get("featured")]
    other = [d["name"] for d in featured if d["parent"] == "other"]
    print(f"{len(updates)} tarif işlendi, {len(counts)} farklı malzeme adı bulundu.")
    print(f"{len(items)} ürün oluşturuldu (en az {MIN_RECIPES} tarifte geçenler): "
          f"{len(featured)} popüler (kategori sayfalarında), {len(items) - len(featured)} nadir "
          f"(sadece aramada).")
    print(f"Popüler ürünlerden 'Diğer'e düşen {len(other)}: {', '.join(sorted(other))}")
    print(f"İsteğe bağlı işaretlenen malzeme: {optional_total}")
    print(f"Tüm malzemeleri katalogla eşleşen tarif: {fully} / {len(updates)}")
    print(f"Diyet dağılımı: vegan {diets['vegan']}, vejetaryen {diets['vegetarian']}, "
          f"diğer {diets['none']}")
    print("Ayrıntılı liste: ingredient_report.csv")


if __name__ == "__main__":
    main()