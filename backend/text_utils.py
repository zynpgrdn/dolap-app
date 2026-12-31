"""Tarif malzeme satırlarını ürün adına çeviren yardımcılar.

Örnek: "2 su bardağı kırmızı mercimek"  ->  ["kırmızı mercimek"]
       "Tuz, karabiber (isteğe göre)"   ->  ["tuz", "karabiber"]
"""
import re
import unicodedata

# Aynı şeyin farklı yazımları -> tek ad. Ekip olarak buraya ekleme yapın.
ALIASES = {
    "kuru soğan": "soğan",
    "tereyağ": "tereyağı",
    "zeytin yağı": "zeytinyağı",
    "sıvıyağ": "sıvı yağ",
    "ayçiçek yağı": "sıvı yağ",
    "ayçiçeği yağı": "sıvı yağ",
    "kara biber": "karabiber",
    "mozarella": "mozzarella",
    "dere otu": "dereotu",
    "taze soğan": "yeşil soğan",
    "şeker": "toz şeker",
    "salça": "domates salçası",
    "yumurta sarısı": "yumurta",
    "yumurta akı": "yumurta",
    "kaşar": "kaşar peyniri",
    "rendelenmiş kaşar": "kaşar peyniri",
    "kıyma": "dana kıyma",
    "kuşbaşı et": "dana kuşbaşı",
    "kuşbaşı": "dana kuşbaşı",
    "maya": "kuru maya",
    "vanilya": "vanilin",
    "kırmızı toz biber": "toz biber",
    "kırmızı pul biber": "pul biber",
    "un": "buğday unu",
    "sızma zeytinyağı": "zeytinyağı",
    "küncü": "susam",
    "pulbiber": "pul biber",
    "çörekotu": "çörek otu",
    "limonun suyu": "limon suyu",
    "zeytinyağ": "zeytinyağı",
    "maydonoz": "maydanoz",
    "kaya tuzu": "tuz",
    "şişe maden suyu": "maden suyu",
    "kornişon turşu": "kornişon turşusu",
    "tozşeker": "toz şeker",
    "tozbiber": "toz biber",
    "kremşanti": "krem şanti",
    "balkabağı": "bal kabağı",
    "kırmızı pulbiber": "pul biber",
    "milföy hamuru": "milföy",
    "kaşar rendesi": "kaşar peyniri",
    "kavrulmuş kadayıf": "kadayıf",
    "burçak bisküvi": "bisküvi",
    "içme suyu": "su",
    "buz": "su",
    "üzüm sirkesi": "sirke",
    "karışık salça": "domates salçası",
    "vanilya özü": "vanilin",
    "panko": "galeta unu",
    "parmak şeker": "toz şeker",
    "beyaz şeker": "toz şeker",
    "portakalın suyu": "portakal suyu",
    "limonun kabuğu": "limon kabuğu",
    "buz küpleri": "su",
    "ekmeklik un": "buğday unu",
    "civarı un": "buğday unu",
    "yemek kaşığından salça": "domates salçası",
    "aktif ekşi maya": "kuru maya",
    "pk vanilya": "vanilin",
    "vita yağı": "margarin",
    "inin sarısı": "yumurta",
    "kırmızı tozbiber": "toz biber",
    "toz kırmızıbiber": "toz biber",
    "vanilya özütü": "vanilin",
    "yeni bahar": "yenibahar",
    "yedibahar": "yenibahar",
    "yumurtanın akı": "yumurta",
    "yumurtanın sarısı": "yumurta",
    "yumurtanın beyazı": "yumurta",
    "birinin sarısı": "yumurta",
    "mozarella peyniri": "mozzarella",
    "kültür mantarı": "mantar",
    "sarmısak": "sarımsak",
    "teremyağı": "tereyağı",
    "teremyağ": "tereyağı",
    "tuzsuz tereyağ": "tereyağı",
    "tuzsuz tereyağı": "tereyağı",
    "yemek tereyağ": "tereyağı",
    "sivribiber": "sivri biber",
    "yeşilbiber": "yeşil biber",
    "kurusoğan": "soğan",
    "kurunane": "kuru nane",
    "limonsuyu": "limon suyu",
    "pudraşekeri": "pudra şekeri",
    "hindistancevizi": "hindistan cevizi",
    "kedidili": "kedi dili",
    "sıvıyağı": "sıvı yağ",
    "galete unu": "galeta unu",
    "galeta": "galeta unu",
    "guark": "quark",
    "magerquark": "quark",
    "pulbiberi": "pul biber",
    "ev yoğurdu": "yoğurt",
    "süzme": "süzme yoğurt",
    "poşet kremşanti": "krem şanti",
    "toz kremşanti": "krem şanti",
    "sade kremşanti": "krem şanti",
    "şişe soda": "soda",
    "sade soda": "soda",
    "orman meyveleri": "orman meyvesi",
    "dal dere otu": "dereotu",
    "dal maydonoz": "maydanoz",
    "tavukgöğsü": "tavuk göğsü",
    "çupra": "çipura",
    "şekerli vanilya": "vanilin",
    "limonun kabuğunun": "limon kabuğu",
    "çorba kaşığı tereyağ": "tereyağı",
    "etimek": "ekmek",
    "kırmızıbiber": "toz biber",
    "kırmızı toz biberi": "toz biber",
    "balkabağı püresi": "bal kabağı",
    "ayçekirdeği": "ay çekirdeği",
    "döğme": "dövme",
    "taze kaşar": "kaşar peyniri",
    "çay şekeri": "toz şeker",
    "kaşığı un": "buğday unu",
    "bardağı su": "su",
    "tencere su": "su",
    "eksik su": "su",
    "soğanın": "soğan",
    "normal şeker": "toz şeker",
    "inek sütü": "süt",
    "deniz tuzu": "tuz",
    "çedar peyniri": "cheddar",
    "yaprak güllaç": "güllaç yaprağı",
    "yaprak kıvırcık": "kıvırcık",
    "limon kabuğu rendesi": "limon kabuğu",
    "limonun kabuğunun rendesi": "limon kabuğu",
    "portakalın kabuğu": "portakal kabuğu",
    "kapya": "kapya biber",
    "maskarpone": "mascarpone",
    "toz şanti": "krem şanti",
    "vanilya çubuğu": "vanilin",
    "yabanmersini": "yaban mersini",
    "top dondurma": "dondurma",
    "vanilyalı puding": "puding tozu",
    "vanilyalı puding tozu": "puding tozu",
    "akı": "yumurta",
    "akları": "yumurta",
    "acı pulbiber": "pul biber",
    # #15 görsel raporunda çıkan farklı yazımlar
    "ezine": "ezine peyniri",
    "ben ezine": "ezine peyniri",
    "tulum": "tulum peyniri",
    "seker": "toz şeker",
    "kabartma": "kabartma tozu",
    "kabartma tozunu": "kabartma tozu",
    "kabarma tozu": "kabartma tozu",
    "kabartmatozu": "kabartma tozu",
    "hamur kabartma tozu": "kabartma tozu",
    "kasar": "kaşar peyniri",
    "kaşar peynir": "kaşar peyniri",
    "rende kaşar": "kaşar peyniri",
    "rende kaşar peyniri": "kaşar peyniri",
    "eski kaşar": "kaşar peyniri",
    "chedar peyniri": "cheddar",
    "cheddar peyniri": "cheddar",
    "çedar": "cheddar",
    "pamesan peyniri": "parmesan peyniri",
    "permasan peyniri": "parmesan peyniri",
    "parmesan": "parmesan peyniri",
    "mozeralla peyniri": "mozzarella",
    "mozzarella peyniri": "mozzarella",
    "patetes": "patates",
    "zerdaçal": "zerdeçal",
    "avakado": "avokado",
    "nișasta": "nişasta",
    "nişastayı": "nişasta",
    "krempeynir": "krem peynir",
    "krem peyniri": "krem peynir",
    "ayçiçekyağı": "sıvı yağ",
    "sıvı yağı": "sıvı yağ",
    "çiçek yağı": "sıvı yağ",
    "narekşisi": "nar ekşisi",
    "limontuzu": "limon tuzu",
    "kapyabiber": "kapya biber",
    "frenküzümü": "frenk üzümü",
    "ceviziçi": "ceviz içi",
    "currybaharatı": "köri",
    "curry": "köri",
    "köri baharatı": "köri",
    "kusuzumu": "kuş üzümü",
    "sağan": "soğan",
    "toz kırmızıbıber": "toz biber",
    "tatlı tozbiber": "toz biber",
    "yeşil sivribiber": "sivri biber",
    "tavuk kanadı": "tavuk kanat",
    "tavuk budu": "tavuk but",
    "labne peynir": "labne",
    "labne peyniri": "labne",
    "kakoo": "kakao",
    "lor": "lor peyniri",
    "lor peynir": "lor peyniri",
    "bebe bisküvisi": "bebek bisküvisi",
    "pudra şeker": "pudra şekeri",
    "pudra şekerini": "pudra şekeri",
    "semiz otu": "semizotu",
    "spaghetti": "spagetti",
    "yerfıstığı": "yer fıstığı",
    "kayatuzu": "tuz",
    "şekeri": "toz şeker",
    "unu": "buğday unu",
    "tuzu": "tuz",
    "suya": "su",
    "salçası": "domates salçası",
    "domates salça": "domates salçası",
    "yemek salça": "domates salçası",
    "basmati pirinç": "basmati pirinci",
    "beyaz peyniri": "beyaz peynir",
    "hindistancevizi yağı": "hindistan cevizi yağı",
}

# Miktar / ölçü / hazırlık sözcükleri (çok kelimeliler önce gelecek şekilde sıralanır)
_NOISE = [
    "su bardağı", "çay bardağı", "yemek kaşığı", "tatlı kaşığı", "çay kaşığı",
    "kahve kaşığı", "kahve fincanı", "orta boy", "büyük boy", "küçük boy",
    "bir tutam", "bir miktar", "yeteri kadar", "yeterince", "aldığı kadar",
    "göz kararı", "isteğe bağlı", "isteğe göre", "isteğinize göre", "tercihinize göre",
    "istenilirse", "istenirse", "isterseniz", "arzuya göre", "oda sıcaklığında",
    "küp küp", "ince ince", "çeyrek", "yarım", "buçuk", "birkaç", "biraz",
    "bir", "iki", "üç", "dört", "beş", "altı", "yedi", "sekiz", "on",
    "tutam", "avuç", "demet", "diş", "adet", "tane", "paket", "kase", "kutu",
    "kavanoz", "dilim", "kepçe", "litre", "lt", "ml", "gr", "gram", "g", "kg",
    "kilo", "bardak", "fincan", "kaşık", "silme", "tepeleme", "dolusu", "kadar",
    "büyük", "orta", "küçük", "boy", "iri", "ince", "küp", "doğranmış",
    "rendelenmiş", "haşlanmış", "kıyılmış", "dilimlenmiş", "soyulmuş", "ezilmiş",
    "erimiş", "eritilmiş", "çekilmiş", "dövülmüş", "süzülmüş", "ılık", "sıcak",
    "soğuk", "kaynar", "kaynamış", "hazır", "dolu", "fazla", "az", "yaklaşık",
    "er", "ar", "şer", "şar", "birer", "ikişer", "üçer", "dörder", "beşer", "yarımşar",
    "parça", "parçası", "parçaları", "şeklinde", "naturel", "natürel",
    "yağlı", "yağsız", "tam yağlı", "az yağlı", "light", "tercihen", "opsiyonel",
    "kontrollü ekleyin", "kontrollü", "ekleyin", "şart değil", "oda ısısında", "yumuşak",
    "yumuşamış", "kullandım", "üzerine", "parmak eksik",
    "olmasada olur", "gerekirse", "kişi başı", "toplam", "küçükse", "ölçüm",
    "çok olmayacak", "şeritler halinde kesilmiş", "suyu sıkılmış", "istediğiniz",
    "şekersiz", "su bardağından", "çay bardağından", "yemek kaşığından", "tatlı kaşığından",
    "çay kaşığından", "civarı", "çimdik", "bir çimdik",
    "kişi sayısına göre ayarlayın", "kişi sayısına göre", "damak tadınıza göre",
    "damak zevkinize göre", "kendinize göre", "keyfinize göre", "dilediğiniz kadar", "tercihe bağlı", "tercihe göre", "evde ne varsa",
    "oda sıcaklığı", "oda ısısı", "sıcağa yakın", "piştikten sonra",
    "rondodan geçirilmiş", "ikiye bölünmüş", "kendiniz rendeleyin", "yavaş yavaş",
    "parçalanmış", "ufalanmış", "kırılmış", "çırpılmış", "karıştırılmış", "temizlenmiş",
    "közlenmiş", "litrelik", "tepeli", "toplamda", "rendesi", "olmasa da olur", "olmasın", "büyükse", "ekleyelim",
    "elenmiş", "yıkanmış", "jülyen", "ölçüsü", "kontrolü", "artı",
    "alabildiği kadar", "alabildiğince", "alabildiği", "aldığı",
    # #15 görsel raporunda ürün adına karışmış bulunan ölçü / hazırlık sözcükleri
    "çorba kaşığının ucuyla",
    "çay kaşığının ucuyla",
    "tatlı kaşığının ucuyla",
    "ucuyla",
    "çorba kaşığı",
    "su bardağına yakın",
    "çay bardağına yakın",
    "çay bardağının yarısı",
    "kiloya yakın",
    "litreye yakın",
    "yakın",
    "kilogram",
    "kilodan",
    "yeteri miktarda",
    "miktarda",
    "miktarı",
    "miktar",
    "subardağı",
    "su bardagı",
    "kibrit kutusu",
    "türk kahvesi fincanı",
    "yemekkaşığı",
    "çorba kasesi",
    "lik bardakla",
    "gramlık",
    "grlık",
    "fiske",
    "bolca",
    "bol",
    "azıcık",
    "doluca",
    "iyice",
    "sadece",
    "kaç",
    "demek",
    "dal",
    "bağ",
    "baş",
    "sap",
    "kelle",
    "kalın",
    "uzun",
    "ufak",
    "ortaboy",
    "poşet",
    "pk",
    "cm",
    "mg",
    "olgunlaşmış",
    "olgun",
    "ayıklanmış",
    "çekirdeksiz",
    "kılçıksız",
    "derisiz",
    "tanesiz",
    "seyreltilmiş",
    "yumuşatılmış",
    "ıslatılmış",
    "önceden",
    "bekletilmiş",
    "soğumuş",
    "buz gibi",
    "buzlu",
    "klorsuz",
    "normal",
    "organik",
    "günlük",
    "tam",
    "tüm",
    "bütün",
    "kırık",
    "kıyım",
    "öğütülmüş",
    "kavrulmuş",
    "dondurulmuş",
    "donmuş",
    "dondurucudan",
    "buzluktan",
    "ben",
    "benim",
    "yemek",
    "arzunuza göre",
    "arzuya bağlı",
    "damak tadına göre",
    "damak zevkine göre",
    "kıvamına göre",
    "kıvama göre",
    "büyüklüğüne göre",
    "tercihinize bağlı",
    "mümkünse",
    "lütfen",
    "tahmini",
    "herhangi",
    "her birine",

]
_NOISE_RE = re.compile(
    r"(?<!\w)(" + "|".join(re.escape(w) for w in sorted(_NOISE, key=len, reverse=True)) + r")(?!\w)"
)
# Fiil gibi biten kelimeler ("kullanabilirsiniz", "ekledim", "olacak") malzeme değil, tarif cümlesi
_VERB_RE = re.compile(
    r"(?:abilirsiniz|ebilirsiniz|ılabilir|ilebilir|dım|dim|dum|düm|tım|tim|yor|yorum|malı|meli"
    r"|acak|ecek|ılır|ilir|ulur|ülür|ayın|eyin|ırın|irin|unuz|ünüz|ınız|iniz|sun|sün|sın|olun"
    r"|olur|değil|yoruz|alım|elim|acağız|eceğiz|ırken|irken|urken|ürken|dığım|diğim|ldı|ldi|değişir|değişebilir)$"
)
_SPLIT_RE = re.compile(r",|;|/|(?<!\w)(?:ve|veya|ya da|yada|ile)(?!\w)")


def tr_lower(text: str) -> str:
    return text.replace("I", "ı").replace("İ", "i").lower()


def slugify(text: str) -> str:
    table = str.maketrans("çğıöşüâî", "cgiosuai")
    return re.sub(r"[^a-z0-9]+", "-", tr_lower(text).translate(table)).strip("-")


def canonical(name: str) -> str:
    return ALIASES.get(name, name)


# Bu ifadelerin geçtiği malzeme satırı isteğe bağlıdır: dolapta olmasa da tarif yapılabilir
OPTIONAL_MARKERS = [
    "isteğe bağlı", "isteğe göre", "arzuya göre", "arzu edilirse", "arzu ederseniz", "opsiyonel",
    "varsa", "olmasa da olur", "olmasada olur", "şart değil", "süslemek için", "süsleme için",
    "süslemesi için", "süslemek için", "üzeri için", "üzerine", "servis için", "sunum için",
    "dilerseniz", "tercihe bağlı", "isteğinize göre", "tercihinize göre", "istenilirse",
    "istenirse", "isterseniz", "damak tadınıza göre", "damak zevkinize göre", "kendinize göre",
    "tercihe göre", "keyfinize göre", "dilediğiniz",
]
# "Üzeri için:" gibi başlıkların altındaki satırlar da isteğe bağlıdır
OPTIONAL_SECTIONS = ["üzeri", "üzerine", "süsle", "servis", "sunum", "garnitür"]


def _clean_line(line: str) -> str:
    return tr_lower(unicodedata.normalize("NFC", line)).strip()


def is_optional(line: str) -> bool:
    text = _clean_line(line)
    return any(m in text for m in OPTIONAL_MARKERS)


def section_header(line: str) -> bool | None:
    """Satır bir bölüm başlığıysa ("Üzeri için:") isteğe bağlı olup olmadığını, değilse None döner."""
    text = _clean_line(line)
    if not text.endswith(":"):
        return None
    return any(m in text for m in OPTIONAL_SECTIONS)


def ingredient_names(line: str) -> list[str]:
    """Tek bir malzeme satırından ürün adlarını çıkarır."""
    text = tr_lower(unicodedata.normalize("NFC", line))   # "s" + "̧" -> "ş"
    if ":" in text:                                        # "İç harcı için: soğan"
        text = text.split(":", 1)[1]
    text = re.sub(r"^.*?(?<!\w)için(?!\w)", " ", text)       # "kızartmak için sıvı yağ"
    # Parantez içi ayrı bir aday olur: "küncü (susam) ezmesi" -> "küncü ezmesi" + "susam"
    inner = re.findall(r"\((.*?)\)|\[(.*?)\]", text)
    text = re.sub(r"\(.*?\)|\[.*?\]", " ", text)
    text = ",".join([text, *(a or b for a, b in inner)])
    text = re.sub(r"[\d½¼¾⅓⅔.,/-]*\d[\d½¼¾⅓⅔.,/-]*|[½¼¾⅓⅔]", " , ", text)  # sayılar (araya virgül)
    text = re.sub(r"['’`]", " ", text)                      # 1'er -> 1 er
    names = []
    for part in _SPLIT_RE.split(text):
        if not part:
            continue
        part = _NOISE_RE.sub(" ", part)
        part = re.sub(r"[^\wçğıöşü ]", " ", part)
        part = re.sub(r"\s+", " ", part).strip()
        if any(_VERB_RE.search(w) for w in part.split()):
            continue
        if 2 <= len(part) <= 45 and len(part.split()) <= 6:
            name = canonical(part)
            if name not in names:
                names.append(name)
    return names


def resolve(name: str, known: list[str]) -> list[str]:
    """Bilinen ürün değilse içindeki bilinen ürünleri bulur.

    known: sık geçen adlar, uzundan kısaya sıralı.
    "tereyağı parçaları" -> ["tereyağı"], "kuru soğan tereyağı" -> ["tereyağı", "soğan"]
    """
    if name in known:
        return [name]
    found, rest = [], f" {name} "
    for k in known:
        if len(k) >= 3 and f" {k} " in rest:
            found.append(k)
            rest = rest.replace(f" {k} ", "  ")
    return found or [name]