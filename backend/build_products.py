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
import sys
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
    ("drinks", "İçecek", None, "🥤", 14, "packaged", 3, [], []),
    ("other", "Diğer", None, "🧺", 15, "packaged", 7, [], []),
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
               "badem unu", "fındık unu", "tost kaşarı", "tost peyniri"],
    "lactose": _PLANT_MILKS + ["hindistan cevizi kreması", "hindistan cevizi yoğurdu"],
    "dairy": _PLANT_MILKS + ["hindistan cevizi kreması", "hindistan cevizi yoğurdu"],
    "walnut": ["hindistan cevizi"],
    "peanut": ["çam fıstığı", "antep fıstığı"],
    "honey": ["bal kabağı"],
    "meat": ["eti form", "soya eti", "soya kıyması", "hindistan cevizi eti", "vegan", "bitkisel",
             "sebze bulyon", "mantar bulyon"],
}

# ---- V04: "Diğer"de kalan ürünlerin kategorileri (2 Ocak 2027 listesinden) ----
_MORE_CATEGORY = {
    "drinks": ["maden suyu", "soda", "gazoz", "kola", "fanta", "sprite", "limonata", "şalgam suyu",
               "çay", "siyah çay", "yeşil çay", "demlenmiş çay", "çay demi", "ıhlamur", "salep",
               "hibiskus", "matcha", "meyve suyu", "karışık meyve suyu", "efnan bitkisel karışım"],
    "greens": ["ebegümeci", "tarhun", "karnıyarık otu", "ısırgan", "ısırgan otu", "madımak",
               "şevketi bostan", "arapsaçı", "iceberg", "lolorosso", "göbek salata", "salata",
               "karışık salata", "karışık ot", "taze yaprak", "salamura yaprak", "ışgın", "işkin"],
    "vegetables": ["soya filizi", "mevsim sebzeleri", "balkabağı", "ravent", "şalgam",
                   "sushi yosunu", "nori"],
    "fruits": ["karışık meyve", "taze meyve", "kumkuat", "ejder meyvesi", "avocado", "lime",
               "kelek", "koruk"],
    "spices": ["karnıyarık otu tozu", "salata tozu", "kajun", "garam masala", "chili",
               "tatlı pulbiber", "haspir", "çemen", "fajita", "gül", "lavanta"],
    "sauces": ["sebze suyu", "koruk suyu", "sriracha", "wasabi", "knorr", "chili sos",
               "salata sosu"],
    # "çay"/"salata" kelimesi ölçü ve sos adlarını kapmasın (en uzun eşleşme kazanır)
    "basics": ["çay bardağı", "çay bardağına", "çay bardağının", "çay kaşığı", "çay kaşığının"],
    "baking": ["eti form", "gül suyu", "vanilya", "kuvertür", "bitter kuvertür", "bitter karışık",
               "sütlü bitter karışık", "karamel", "beze", "bonibon", "marshmallow", "jöle",
               "pandispanya", "şanti", "şanti tozu", "kakaolu şanti", "kakaolu kremşanti",
               "krem tartar", "nuga", "raffaello", "marzipan", "fındıklı draje", "toffifee",
               "oreo", "çokokrem", "lotus", "lotus kremi", "paradies creme", "paradiscreme",
               "creme ole", "monk meyve tatlandırıcısı", "keçiboynuzu özü", "gül lokumu", "petibeurre"],
    "breakfast": ["akçaağaç şurubu"],
    "grains": ["gnocchi", "lazanya", "yaprak lazanya", "penne", "tortellini", "fettucine",
               "fettuccine", "burçak", "çiğ köfte"],
    "bakery": ["tost", "kruton", "çubuk kraker"],
    "nuts": ["kuruyemiş", "gün kurusu", "kenevir", "çedene", "karnıyarık otu tohumu"],
    "oils": ["sanayağ"],
    "cheese": ["pınar beyaz", "gorgonzola", "hellim", "izmir tulum", "kolot", "ekşimik",
               "künefelik"],
    "dairy": ["buttermilk"],
    "chicken": ["bıldırcın"],
    "red-meat": ["köfte", "kaburga", "döner", "jambon", "kemik"],
    "seafood": ["surimi", "yengeç surimi", "ançüez"],
}
for _cat, _kws in _MORE_CATEGORY.items():
    CATEGORY_KEYWORDS.setdefault(_cat, []).extend(_kws)

# Taşınan ürünlerin alerjen ve hayvansal bilgisi (V06)
for _tag, _kws in {
    "gluten": ["eti form", "gnocchi", "fettucine", "pandispanya", "oreo", "lotus", "tost", "burçak",
               "petibeurre", "çiğ köfte"],
    "egg": ["beze", "pandispanya"],
    "lactose": ["şanti", "buttermilk", "pınar beyaz", "gorgonzola", "hellim", "izmir tulum",
                "kolot", "ekşimik", "künefelik", "raffaello", "toffifee", "çokokrem", "bonibon"],
    "hazelnut": ["fındıklı", "toffifee", "çokokrem", "nuga", "kuruyemiş"],
    "almond": ["marzipan", "raffaello", "kuruyemiş"],
    "walnut": ["kuruyemiş"],
    "peanut": ["kuruyemiş"],
    # balık alerjeni "seafood" kategorisinden gelir (surimi, ançüez yukarıda)
}.items():
    ALLERGEN_KEYWORDS[_tag].extend(_kws)
for _tag, _kws in {
    "dairy": ["şanti", "buttermilk", "raffaello", "toffifee", "çokokrem", "bonibon"],
    "egg": ["beze", "pandispanya"],
    # jelatin içerir
    "meat": ["kaburga", "döner", "kemik", "bıldırcın", "marshmallow", "jöle"],
    "fish": ["surimi"],
}.items():
    ANIMAL_KEYWORDS[_tag].extend(_kws)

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
    # Kuru çay ve bitki çayları, şişe/kutu içecekler açılınca da çabuk bozulmaz
    "çay": {"shelf_life_days": 365}, "siyah çay": {"shelf_life_days": 365},
    "yeşil çay": {"shelf_life_days": 365}, "hibiskus": {"shelf_life_days": 365},
    "ıhlamur": {"shelf_life_days": 365}, "salep": {"shelf_life_days": 180},
    "matcha": {"shelf_life_days": 180},
}
# Ürün olmasını istemediğiniz adlar (rapora bakıp ekleyin)
IGNORE = {
    # V07: hiç önerilmeyen tariflerdeki yiyecek olmayan adlar (unmatched_report.csv, 2 Ocak 2027)
    "toz olarak", "kadardan", "evde yapılmış olan", "litresi haşlama aşamasında",
    "yıkanıp süzüldüğünde", "kavanozun su", "ağırlık", "eritilip soğutulmuş", "bölgeden", "alıp",
    "konserveden", "uzunluğunda kesilmiş", "kremanın içinde çözülmüş", "beyazıyla birlikte",
    "ama ele yapışmayan", "marketten", "eriyip soğutulmuş", "ekle", "gün tazelenmelidir",
    "sütlü tercih sizin", "tık", "ayrılcak", "liflerine ayrılmış", "metro", "soğuyunca eklenir",
    "olursa", "koymayabilirsinizde", "beyazı ayrı", "ölçüsüyle", "kabukları soyulup",
    "kıkırdakları alınmış", "tavanın", "hafifçe", "etin kısmı", "gece suda",
    "kıvamı koyu azar azar ilave edin", "düz", "ayrılmış", "sıkıştırılmış", "parçalara ayrılmış",
    "üzerini geçene", "yağ oranlı", "dolgu malzemeleri", "üçgen olanlardan", "tütsülenmiş",
    "yarısını kullanın", "siz", "julien", "julyen", "bunun yerine", "suda çözülmüş",
    "salçası tuzluysa daha", "çay bardağını", "yağ içeriği önemsiz", "değilse sıkın",
    "derisi çıkarılmış", "biri hamura yoğurda", "yoğun kısmı", "gece öncesinden suda",
    "vaktimiz yoksa", "çekidekleri çıkarılmış", "çok sotelenmiş", "civarında", "açık renk",
    "tuzu alınmış", "oda sıcaklığın da", "yağını süzün", "kırmızı renk",
    "gulaş yapacağım derseniz ona göre doğrar", "minik küpler halinde", "beyazı ayrılmış", "yaş",
    "kişi içindir", "suda beklemiş", "yoksa dörde böl", "eğer ise", "size bağlı", "si",
    "rendelenerek", "oyduğumuzu", "uçlardan taze", "oda ısında", "her birinden", "kırıklanmış",
    "milim", "benmari usulü eriterek", "en son konur", "geri kalan", "suyu sürahiye aktarın",
    "çok küpler halinde", "hamurumuz kulak memesi yumuşaklığına gelene", "gramdı", "çırparken",
    "olandan", "beyazından", "ufalanmıs", "çok tavsiye etmesem de", "akı dışına",
    "malzemelerin üzerini parmak geçmesi gerek", "rendeleyip suyunu sıkın", "şişe başı",
    "borcamın", "bu malzemelerden", "buzdolabında bulunur", "olsa daha iyi olurmuş", "soyun",
    "parçalar kesin", "taneleri", "süzme yoksa", "katı yerinden kullanın", "yaprak kısmı",
    "her çeşitten", "kaşığın tersi", "hamuruna", "kendi yaptığım sosu", "birinin akı yüzüne",
    "bende", "l büyüklükte", "ele yapışırsa daha", "da su", "hamura", "şerbete", "olan unu", "cup",
    "silik", "yuvarlak formda", "unumuzu", "olarak kullanın", "benmari usulü eritip", "soyulup",
    "sarısı yüzüne akı içine", "en sona lazım", "koyu kısmından", "tel", "bardaktan sonrasını",
    "yazdan yapılıp kavanozlara koyduğum", "boyuta bağlı olarak", "un eklenicek",
    "hamur kendini toparlayana", "ele yapışıyorsa azar azar", "çekilmemiş",
    "un klasik kurabiye hamuru kıvamında", "un yani",
    "kabuğuyla birlikte parçalar halinde kesilmiş", "preslenmiş", "fıstığı olmayanlar",
    "filetosu çıkarılmış", "yuvarlak", "hafif ele yapışan", "istenen", "yeşil uç kısımlarından",
    "birini yeşil", "poşetin teki", "süzme olursa daha iyi", "geceden suyla ıslatın",
    "kıvamı sert", "bulgurların üzerini geçmesin", "iç kısımlarından", "sulu", "tabakta kalan yağ",
    "kişi sayınıza göre", "her unun su alma kapasitesi farklıdır", "diyabetikler",
    "stevia tatlandırıcı kullanabilirler", "yağ yerine", "kalınlığında kesilmiş",
    "şeker severlerin isteğine bağlı", "parçaya bölüp", "gün dolapta dinlendiren",
    "dakika bekletilip", "acısı size kalmış", "kontrol edin", "genelde", "şeker kullanacaksanız",
    "tahminen", "çıtır olması olması şart", "yarısına", "diğer yarısına", "sarısı hamurun içine",
    "küpler halinde kesilmiş", "taneleri çıkarıldığında", "tavada rengi dönene kavurun",
    "çekirdeğini çıkarıp parçaya kesin", "boylarını eşit", "kabaklarınızın boyu", "un hafif",
    "buzlukta kalıplaşmış haliyle kalıp", "litreden", "kaşıkla yapıyorsanız", "esmer",
    "beyaz fark etmez", "yaprak tuzuna göre ayarlanır", "her bardağa", "alt tabana",
    "hurmayı suda", "dakika bekletip", "dondurucuya koymuştum", "eklenir", "ununa göre",
    "tuzlu ise tuzu koymaya gerek yok", "bu aralar pazarlarda mevcut",
    "şu aralar pazarlarda mevcut", "bu ölçüler", "içindir", "suyla birlikte", "hamurum", "sapını",
    "çoğaltabilinir", "boysa", "harras marka", "özellikle yaprak kısımları", "ufaksa",
    "yemeğe lezzet verir", "tarafıyla", "çekirdekli", "ister", "ister kuru", "su bardağın",
    "üzeri yağ oranı", "kullandık", "e bölünür", "kalınlıkta", "kabuğu şekilde", "foto",
    "tercih leibniz", "typ", "kabuğunu soyun", "patlıcanları kaynak", "dakika kaynatın",
    "en düşük yağ oranlı", "içi", "sütlü tercihinize kalmış", "ihtiyaç olursa", "paketin içinden",
    "tanesini", "salça oranına göre", "yarı yarıya ikisinden", "akı kenarlarına",
    "istenilen sayıda", "azar azar eklenir", "kalınlıkta kesin", "ortadan kesin",
    "olursa daha iyi", "elmaların üstüne", "et pişmemişse", "ye bölünmüş",
    "bardağın geri kalanı su", "kare olanlardan", "katı kısmından", "sulu tarafı",
    "ihtiyaca göre artırıp azaltın", "hangisi olursa fark etmez", "ucu şeker", "diri seviyorsanız",
    "yeterli olacaktır", "paketin üzerindeki ölçütlere göre", "oluyorlar", "damak zevkinize",
    "sıkılmış", "benimkiler inceydi", "fakat sizler azar azar ilave edin", "efsane lezzet veriyo",
    "fileto halinde", "yetti", "muhafaza işin buzlukta", "eti form",
    "yumurtanın beyazı ayrıca yine sarısı", "her un suyu farklı çeker", "bu iç harç ölçüsünden",
    "şeritler halinde", "hazırladığımız hamurun üçte biri", "taze yoksa kurusundan", "yeter",
    "bulguru cinsine göre farklılık gösterir", "koyuluğuna siz karar verin", "renklendirme amaçlı",
    "arzunuza bağlı", "hamur kıvamını olana un", "kararınca su", "yeterli oldu", "aktar",
    "nalburdan", "küçüktü", "yeterli gelir", "yazdan yaptığım soslarımdan", "çekirdeği çıkarılmış",
    "küpler halinde", "kez", "sıvı yağda kullanabiliriz", "sade su tercih size kalmış",
    "bardağı eksik", "kalmış peynirler", "istediğimiz farklı baharatlar", "su daha",
    "iç kısmından", "tanesi", "eksik gelirse daha ekleyebiliriz", "yazdan yapılanlardan",
    "boyutu medium", "tercih edin", "kavrulmamıs", "çekirdeklerini çıkartın", "tatlı ekşi olmayan",
    "çok ise", "harcın", "unu eklemenizde fayda var", "mavi", "incecik", "acı şekilde kesin",
    "bardaktan birazcık", "tohumlardan", "her birinden yarımı", "robottan geçirip",
    "pastane usulü", "kalıbınıza göre", "temiz iğne iplik", "yarın kültür mantarı",
    "tencerede yaş pasta", "salatayı harmanladıktan sonra tadına bakarak",
    "ayvanın ekşiliğine göre", "rondodan", "ihtiyacı un", "görseldeki", "yoksa vanilya koyun",
    "marka fark etmez", "çok tatlı seviyorsanız", "halde", "açın topaklanma", "çok doldurmadan",
    "tamamen haliyle", "yarı yarıya kesilmiş", "ortadan ikiye kesip", "elde edeceği",
    "kiloluk su bidonu çıktı", "dilimler kesilmiş", "tek kemik olanlardan",
    "bayat ekmeleri öğütüp", "kulak memesi kıvamına gelene un", "kutulu olanlardan",
    "baharatlardan", "kıvam arttırıcı", "mini", "pazım baya büyüktü", "kaşığına",
    "mantıları pişirdiğimiz sudan", "karabiberle", "kasede", "kez çektirdik",
    "robotta çekilip suyunu sıkarak", "kullanmadık", "size kalmış azaltıp çoğaltmanız mümkün",
    "adeti", "son aşamada", "kutusu", "dalı", "kaynatılmış", "servis ederken",
    "şekerli seviyorsanız", "köftenin içine", "şekilde kesilmiş", "sprey", "sarısını",
    "çok şekerli sevenler", "kontröllü", "tercih size kalmış", "dikkatlice", "her", "kavanoza",
    "hatta biberler ise", "azaltabilirsinizde", "ama siz", "salçanın tuzuna göre ayarlanır",
    "oda sıcaklığın", "beyazı hamura girer", "burada", "duru marka", "fıtı derler", "bardağımı",
    "katı yerinden", "kabuğuyla birlikte", "kerevizim nerdeyse", "vardı", "tatlı size bağlı",
    "çok acı sevmeyenler", "evde yoksa", "haliyle", "üste", "beyazı üstüne", "tadarak", "bu ölçü",
    "en kırmızısından", "türkiyedekiler", "olmamış hali", "kullanın bence", "yumurtalarım",
    "akları arasına", "hamurun içine", "minik olanlardan", "kendinize yapmıyorsanız", "halinde",
    "taze olması önemli", "hangisi elinizde mevcutsa", "lü paketlerden",
    "olandan paketin üzerinde", "yazandan alıp", "belki de daha",
    "peynirinin tuzluysa çok kullanın", "ne o iyi", "ten sonra", "tanesine",
    "incecik küpler halinde kesilmiş", "çiğ", "dolaptan yeni çıkmış", "taze sıkılmış",
    "kendinizin yaptığı", "tereyağ köpürmesin diye", "malzemelerim", "minik minik",
    "çekirdekleri çıkarılmış", "böreğe", "kar", "kabuklarını", "sapları çıkarılmış halde",
    "bıçakla", "iç harca", "sosuna", "dağ gibi un", "akışkan kıvamlı olucak", "muffin kağıdı",
    "kadarını", "azaltıp çoğaltabiliriz", "en olanı", "ikiye kesin", "kıyın", "ise daha kulanın",
    "yumurtanız", "başı", "büyükleri", "şerbet ılıyınca", "toz halinde", "haşlanmamış",
    "yeterlidir", "gramdır", "siyah olanını tercih edin acı olmaz", "kendi yaptığım", "büyüktü",
    "ölçüçü", "azaltabiliriz", "ne tatlı istediğinize bağlı", "kare olarak",
    "börülceler rengini kaybetmesin diye", "şekeri sevenler", "robotta", "suda bekletip",
    "çekirdeleri çıkarılmış", "kıvam sağlamak adına", "yapmayı tercih ettik",
    "kare eğer kareler merdane yardımıyla büyütün", "fotodaki tipte",
    "pudingin arkasındaki tarife göre", "kelepçeli kalıp", "tercih sizin", "çanak",
    "ahşap dil çubuk", "su oranı daha", "un haline getirilmiş", "su bardaklarım",
    "milimlik standart", "rendenin tarafı", "tereyağ oda", "sıcaklığında", "genellikle tek kutuda",
    "düz olsunlar", "yazın dondurduğum", "tercih", "zevkinize göre", "un sonrası",
    "hepsi", "dış", "gluten içerir", "yaprağı çok açmamış", "paketinde",
    "hafif tat versin diye", "sayı tamamen size kalmış", "koyu boza kıvamına gelene", "ufaltılmış",
    "ev salçasıysa ölçüyü azaltın", "kaşar yani", "taze farketmez", "rendeleyip",
    "biz ikisinide koyarız", "dileyenler su da katabilirler", "kullanılan", "esmer olanını",
    "videoda yanlışlıkla", "un demişim", "pardon", "garnitür olarak", "un azar azar hamur olucak",
    "didiklenmiş", "çok aşırı", "yeterliydi", "peynirli olanlardan", "ne ne", "ev", "suyunu sıkın",
    "arttı", "lu", "acı tatlı farketmez", "nasıl seviyorsanız", "gerektiği takdirde",
    "kerevize göre ayarlanır", "diğeri", "plastik tel süzgeç", "tahta", "geceden", "eritilip",
    "akı içine sarısı üstüne", "çeşit çok farketmez", "kare halinde kesilmiş", "susuz", "lb",
    "lbs", "ortadan bölünmüş", "küçüklük", "ıslatılıp", "tahta çubuk",
    "beraber yaprakları", "yok ise bu su", "çiçeklerine ayrılmış", "paketlerin yarısı",
    "eksik gelirse", "pakete göre sütü", "çilekler baya büyüktü", "içerisine", "tk",
    "şerit", "katmanı", "püre halinde", "ezilmesin", "önce", "çözülmüş olarak", "meyve olarak",
    "un kıvamına bakarak", "bıçakla küçültülmüş", "çubuklar", "sarısı birlikte", "odasıcaklığında",
    "paketin üzerindeki miktara göre", "istenildiği", "adetlik", "dondurucuda vardı onu",
    "bizim yağ", "elinizle küçüktün", "ilave edin herkeste farklıdır", "hamburgere",
    "ekleyim", "tatlı seviyorsanız", "tümü", "tuzluysa", "salça tuzluysa dikkatli",
    "kararmış olan", "suyunu süzün", "perde pilav çıkacaktır", "sebzelerin üzerini",
    "bim de içinde ikili satılan", "konserve olursa", "kavanozun yarısı", "makisu sinisi",
    "sufle kaseleri", "katı yeri", "eğer hamur toparlanmazsa", "tarifin sıvı gelirse",
    "celal usta marka", "dörtlü", "katı kıvamda", "suyun içindeyse saat kağıt havluya sarın",
    "daha kalmıştı", "orijinal tarifte yoktu", "tre su", "sarımsağı ne sevdiğinize bağlı",
    "hamurun yarısına", "arttırıp", "gece buzdolabında bekletin", "suluboya fırçası",
    "haşladığımız", "olmazsa olmazı", "her marka un miktarını değiştirir",
    "döş arasındaki boşluktan", "rendelemiş", "suyu sıkılıp atılmış", "yaptığımız yuvalama",
    "türde balık", "taneli", "dünden kalan", "kiloluk kaseler", "koyu yeşil kısmı",
    "ne nede ikisinin arası", "derecelik ısınmış fırına hafif pembeleşene", "çok önemli",
    "marine edilmiş", "sulu çorbasını yapmak için", "kırmızı tercih ederim", "çok yağ",
    "oda sıcaklığına", "dökün toparlanana daha", "sucuğunuzun baharatına göre",
    "kıvamına bakın çok katı", "güveç kap", "idi", "tadına bakarak koyun", "ölçüsüne göre su",
    "turuncu olandan", "tuzsuz kavrulmamış", "katı hamur", "silmeye", "çok diyenler",
    "un akışkan karışım olucak", "köpüğü alınmış", "rondadan geçirilmiş olarak derin",
    "incesinden", "eğer kıvamlı olursa", "koyu yerinden", "siz ne istiyorsanız", "su kap",
    "kapaklı tava", "keskin bıçak", "yaprak pişirme kağıdı", "robottan çekin", "yoksa onun yerine",
    "kabart tozu", "pişirme kağıdı", "mllik klasik", "nardan çıktı", "su parmağından şeker",
    "doğadan marka", "değişsede", "peynirinizin tuzuna da bağlı", "eritip soğumaya bırakın",
    "un çok", "çekilmemiş olarak", "file marketlerde", "cc ölçülü", "boyutta", "çok koyu",
    "çok ama dikkat edin", "fırına vermeden önce", "yavaşça", "pul yok", "ya soslar kullanın",
    "den", "lik ölçüsüyle", "daha güzel", "kağıt pipet", "yumuşaksa", "dk suda bekletin",
    "evde hazırlanır", "çay bardağının dibine", "parmak kalınlığında su", "eksik gelirse eklenir",
    "yarısı iç harçta", "buharda pişirip", "parca", "tazesi", "burun", "yapılışı",
    "sayfamda tarifi var", "kare çikolatadan", "sıra eksik", "dileyen", "kalite un",
    "kıvamı katımsı olucak pankek kıvamında", "yeni kapaklar", "akını içine kullandığımız",
    "dış kısımlarından", "istenilen oranda", "kulak memesi kıvamına gelene", "kızartılmış", "mm ø",
    "siz hangisini tercih ederseniz", "sosu tepsiye döktükten sonra son olarak", "bim",
    "gibi marketlerde var", "gidin", "çıktı ayıklanan taneler", "su ayrıyeten",
    "nerdeyse oldu benimki", "yeşil bölgesini sonra", "hamur elde etmeliyiz", "türk",
    "çok şekerli seviyorsanız", "yapın bu ideal ölçü", "yaprakların tuzuna bakarak koyun",
    "vazgeçilmez metro marketlerde mevcut", "tercih ederseniz", "şantinin kıvamı cıvık ise",
    "bardaktan sonrasını ekleyip azaltıp", "salçaya göre", "kiloluk şeffaf bidon", "içinde",
    "tanesinin", "bendeki yayla marka", "yıkayıp kabuklarını kesip",
    "çok kabuğunun", "un çok cıvıksa", "un ilavesi gerekecektir", "üzerinde yazan ölçü",
    "her paketi", "dikkatli ilave edin", "rondodan geçmiş", "yapmak istiyorsanız",
    "beraber tepsiye alın", "acı seviyorsanız", "limonum küçüktü", "çok hafif", "ayırdığımız",
    "bardağı belki daha", "hemen hemen", "farklı iç", "bardağı un dikkatli ilave edin", "sıvıya",
    "azaltıp", "ölçü sizin damak zevkinize kalmış", "yinede koyun", "meyve sıkacağı",
    "siz sevmenize göre azaltır", "sarı kırmızı yeşil", "kez değiştirilmiş", "havan", "serin",
    "güneş görmeyen alan gerekli", "duruma göre", "derin tencere", "hepsinden",
    "kullanacağımız su miktarına göre", "hesabı", "tuzunu", "pet şişeye", "yoksa beyaz kullanın",
    "koyun hamur olucak", "iç harcına", "pişirme suyuna", "halde su", "tencereye", "kişilik tarif",
    "pakette verilen ölçülerle yapın", "dökün", "doğranınca", "ma yakındı", "doğranmadan",
    "çay k", "diğer malzemeler", "lık ölçü", "ovulmus", "un tercih sizin", "amme",
    "eğer cıvık oldu derseniz", "ne seviyorsanız", "kurabiye poşeti", "hasır ip", "kaşıklar",
    "olan lahanalardan", "yaprak kullanacaksanız en", "sonradan toparlanan hamura", "açın",
    "su hamurun", "üzerindeki tarife göre hazırlanır", "gerektiği su", "garnitürleri",
    "en son üzetine", "e bölün", "ölçüler", "cam ölçüleri", "balon şişirme pompası",
    "hangi olursa", "isteyen", "çekirdeği ayıtlanmış", "isteyen ilave etsin",
    "parmak kalınlığında", "çay bardağının yarısında parmak", "sert hamur elde edin",
    "glazür malzemeleri", "baharatlarını istenilen çeşit",
    "pişen sarmanın suyu üzerinde kalan yağ", "buzluk poşeti", "videoda yaptığım", "kavanozdu",
    "acısız olanlardan", "boylardan", "ne kullanıyorsanız", "bıçak", "yeni kapağı",
    "temiz beyaz renkte tülbent", "damak lezzetinize kalmış", "siz yinede koyun",
    "su bardağının çeyreği yani", "delikli süzek", "sepet", "beyaz undan çok", "kiloluk", "gece",
    "yayık makinası", "mutfak pürmüzü", "aynı ölçü", "güneş",
    "un markasına göre", "ölçümle", "oldu", "serçe parmağınızı soktuğunuzda", "her şey",
    "sarı dışına", "alırı un", "kulplu olanlardan", "kuplu", "silikon tercih edin",
    "teflon tavada", "kalan karışımdan", "hamur kulak memesi kıvamda olcak", "mayayı suda eritin",
    "uzunlardan seçin", "yorgan ipi", "iğne", "cupcake kağıdı", "çile",
    "temiz kullanılmamış kapak", "bici boyası", "kelepçeli dikdörtgen kalıp", "pinoroble select",
    "rinin sarısı yüzüne", "yemek kaşığı", "deste",
    # V05: "Diğer"de kalan yiyecek olmayan adlar (yarım cümle, tarif kalıntısı)
    "kireç", "gibi", "ayarlanır", "şekilde", "şekere", "size kalmış", "ağız tadınıza göre",
    "istenilen", "olan", "ne varsa", "biri", "yarısını", "parçalar halinde", "paketlerden",
    "çatalla", "malzeme", "tabağı", "sotelik", "parmak eksik", "kabuklu", "ev yapımı",
    "haşlama suyu", "çorbanın suyu", "pişmiş", "buzlar", "buz küpü",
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

def _squash(name: str) -> str:
    """Yazım farklarını yok sayan anahtar: boşluk, Türkçe harf, çift harf.
    "tere yağı" / "tereyag" / "terayağ" -> "tereyag" / "terayag"."""
    return sound_key(name).replace(" ", "")


_VOWELS = set("aeiou")


def _one_edit(a: str, b: str) -> bool:
    """a ile b arasında tek harf farkı var mı: bir harf eksik/fazla ya da bir ünlü farklı.
    Ünsüz değişimi sayılmaz ("kuru"/"kuzu", "harcın"/"tarçın" farklı şeyler)."""
    if abs(len(a) - len(b)) > 1 or a[:1] != b[:1]:
        return False
    if len(a) > len(b):
        a, b = b, a
    i = j = diff = 0
    while i < len(a) and j < len(b):
        if a[i] != b[j]:
            diff += 1
            if diff > 1 or (len(a) == len(b) and not {a[i], b[j]} <= _VOWELS):
                return False
            if len(a) == len(b):
                i += 1
            j += 1
        else:
            i += 1
            j += 1
    return diff + (len(b) - j) <= 1


def typo_match(name: str, products_by_key: dict[str, str]) -> str | None:
    """Tek tarifte geçen ve ürün olmayan adı yazım hatasıysa bilinen ürüne bağlar.

    products_by_key: _squash(ürün adı) -> ürün adı (en az MIN_RECIPES tarifte geçenler).
    "sarımısak" -> "sarımsak", "tonbalığı" -> "ton balığı", "terayağ" -> "tereyağı".
    Sadece tek bir aday varsa ve ad yeterince uzunsa (kısa adlarda tek harf çok şey değiştirir).
    """
    keys = {_squash(name)} | {_squash(b) for b in without_possessive(name)}
    for k in keys:
        if len(k) >= 4 and k in products_by_key:
            return products_by_key[k]
    key = _squash(name)
    if len(key) < 7:
        return None
    hits = {v for k, v in products_by_key.items() if abs(len(k) - len(key)) <= 1 and _one_edit(k, key)}
    return hits.pop() if len(hits) == 1 else None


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


# --deneme ile çalışınca kontrol edilir: (ürün adı, beklenen kategori, olması gereken etiketler,
# olmaması gereken etiketler). Etiketler alerjen ya da "hayvansal:..." olabilir.
CHECKS = [
    ("dövme", None, {"gluten"}, set()),
    ("kemalpaşa tatlısı", None, {"gluten", "egg", "lactose"}, set()),
    ("spagetti", None, {"gluten"}, set()),
    ("kedi dili", None, {"gluten", "egg"}, set()),
    ("yulaf sütü", "plant-milk", {"gluten"}, {"lactose"}),
    ("badem sütü", "plant-milk", {"almond"}, {"lactose", "hayvansal:dairy"}),
    ("soya sütü", "plant-milk", {"soy"}, {"lactose", "hayvansal:dairy"}),
    ("kefir", "dairy", {"lactose", "hayvansal:dairy"}, set()),
    ("sütlü çikolata", None, {"lactose", "hayvansal:dairy"}, set()),
    ("bulyon", None, {"hayvansal:meat"}, set()),
    ("tavuk bulyon", None, {"hayvansal:meat"}, set()),
    ("sebze bulyon", None, set(), {"hayvansal:meat"}),
    ("mantı", None, {"gluten", "hayvansal:meat"}, set()),
    ("yengeç", None, {"hayvansal:fish"}, set()),
    ("mercimek köftesi", None, set(), {"hayvansal:meat"}),
    ("tost kaşarı", "cheese", {"lactose"}, {"gluten"}),
    ("maden suyu", "drinks", set(), set()),
    ("soda", "drinks", set(), set()),
    ("çay", "drinks", set(), set()),
    ("ebegümeci", "greens", set(), set()),
    ("gül suyu", "baking", set(), set()),
    ("marshmallow", None, {"hayvansal:meat"}, set()),
    ("su", "basics", set(), set()),
    ("tuz", "basics", set(), set()),
]


def run_checks() -> int:
    errors = 0
    for name, cat, must, must_not in CHECKS:
        c, a, an = classify(name)
        tags = set(a) | {f"hayvansal:{x}" for x in an}
        problems = []
        if cat and c != cat:
            problems.append(f"kategori {c}, beklenen {cat}")
        if must - tags:
            problems.append(f"eksik: {', '.join(sorted(must - tags))}")
        if must_not & tags:
            problems.append(f"olmamalı: {', '.join(sorted(must_not & tags))}")
        errors += bool(problems)
        print(f"  [{'HATA' if problems else 'OK'}] {name}" + (f": {'; '.join(problems)}" if problems else ""))
    return errors


def main():
    # --deneme: veritabanına hiçbir şey yazmaz; ne olacağını hesaplayıp gösterir
    dry = "--deneme" in sys.argv
    if dry:
        print("DENEME: veritabanına yazılmayacak.\n")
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
    # 3. tur (V07): tek tarifte geçen ve hiçbir ürünü içermeyen ad yazım hatasıysa ürüne bağlanır
    products_by_key = {}
    for n, c in sorted(first.items(), key=lambda x: x[1]):   # aynı anahtarda sık geçen kazanır
        if c >= MIN_RECIPES and n not in IGNORE and n not in GENERIC_GROUPS:
            products_by_key[_squash(n)] = n
    typo_fixed = {}
    counts, resolved_by_recipe, ignored_by_recipe = Counter(), {}, {}
    for rid, (names, optional) in per_recipe.items():
        resolved, resolved_optional = [], set()
        for n in names:
            found = resolve(n, known)
            if found == [n] and first[n] < MIN_RECIPES:
                if n not in typo_fixed:
                    typo_fixed[n] = typo_match(n, products_by_key)
                if typo_fixed[n]:
                    found = [typo_fixed[n]]
            for x in found:
                if x in IGNORE:
                    ignored_by_recipe.setdefault(rid, set()).add(x)
                    continue
                if x not in resolved:
                    resolved.append(x)
                    if n in optional:
                        resolved_optional.add(x)
                elif n not in optional:
                    resolved_optional.discard(x)
        counts.update(resolved)
        resolved_by_recipe[rid] = (resolved, resolved_optional)

    typo_fixed = {k: v for k, v in typo_fixed.items() if v}
    print(f"Yazım hatası olarak ürüne bağlanan ad: {len(typo_fixed)} (yazim_duzeltme.csv)")
    with open("yazim_duzeltme.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(["yazilis", "baglandigi_urun"])
        w.writerows(sorted(typo_fixed.items()))
    merged_of = {}
    for v, keep in {**merge, **typo_fixed}.items():
        merged_of.setdefault(keep, []).append(v)
    docs = build_catalog(counts, merged_of)
    # Önce silip sonra yazmak yerine: yeni ürünler üzerine yazılır (yoksa eklenir),
    # eskiler ancak hepsi yazıldıktan sonra silinir. Arada bağlantı koparsa katalog
    # boş kalmaz; eski ve yeni ürünler karışık durur, betik tekrar çalışınca düzelir.
    new_ids = [d["_id"] for d in docs]
    if dry:
        old_ids = set(products.distinct("_id"))
        gone = old_ids - set(new_ids)
        print(f"Katalogdan kalkacak ürün: {len(gone)}, yeni eklenecek ürün: {len(set(new_ids) - old_ids)}")
        orphans = list(db["pantry"].find({"product_id": {"$in": list(gone)}}, {"product_id": 1}))
        print(f"Dolabında kalkacak ürün olan kayıt: {len(orphans)}"
              + (f" ({', '.join(sorted({o['product_id'] for o in orphans}))})" if orphans else ""))
    else:
        products.bulk_write([ReplaceOne({"_id": d["_id"]}, d, upsert=True) for d in docs], ordered=False)
        removed = products.delete_many({"_id": {"$nin": new_ids}}).deleted_count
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
        # Yok sayılan adlar ürün olmaz ama alerjeni kaybolmasın ("dağ gibi un" yine gluten)
        for n in ignored_by_recipe.get(rid, ()):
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
    if not dry:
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
    if dry:
        by_cat = Counter(d["category"] for d in items)
        print("\nKategorilere göre ürün: " + ", ".join(f"{CATS[c][1]} {n}" for c, n in by_cat.most_common()))
        print("\nAlerjen / vegan / kategori kontrolleri:")
        errors = run_checks()
        print(f"\n{'Hepsi doğru.' if not errors else f'{errors} HATA var.'} Veritabanına bir şey yazılmadı.")


if __name__ == "__main__":
    main()