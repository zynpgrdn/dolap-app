"""Atlas'taki GERÇEK veriyi denetler. SADECE OKUR, hiçbir şeyi değiştirmez.

    cd backend
    python db_kontrol.py

[HATA]  düzeltilmeli   [UYARI] bakılmalı   [OK] sorun yok
"""
import os
import re
from collections import Counter

from dotenv import load_dotenv
from pymongo import MongoClient

UNITS = {"adet", "paket", "g", "kg", "ml", "l"}
GLUTENLI = re.compile(r"spagetti|noodle|mantı|yarma|dövme|kedi dili|petibör|kemalpaşa|yulaf|makarna|bulgur|kek\b", re.I)
SUTLU = re.compile(r"kefir|krem şanti|sütlü|puding|dondurma|labne|krema", re.I)
HAYVANSAL = re.compile(r"bulyon|yengeç|kedi dili|mantı|kefir|krem şanti|sütlü|jelatin", re.I)
sorun = Counter()


def yaz(seviye, baslik, liste=(), sayi=None):
    n = len(liste) if sayi is None else sayi
    if n == 0:
        print(f"[OK]    {baslik}")
        return
    sorun[seviye] += 1
    ornek = ", ".join(str(x) for x in list(liste)[:8])
    print(f"[{seviye}]".ljust(8) + f"{baslik}: {n}" + (f"  → ör. {ornek}" if ornek else ""))


def indeksler(kol):
    return {tuple(k for k, _ in i["key"]) for i in kol.index_information().values()}


def main():
    load_dotenv()
    db = MongoClient(os.getenv("MONGO_URI"), tz_aware=True)[os.getenv("DB_ADI", "dolap_app")]
    users, products, recipes, pantry = db["users"], db["products"], db["recipes"], db["pantry"]
    U = list(users.find({}, {"verification": 0}))
    P = {p["_id"]: p for p in products.find()}
    R = list(recipes.find({}, {"raw_ingredients": 1, "instructions": 1, "title": 1, "image": 1, "course": 1,
                               "product_ids": 1, "optional_product_ids": 1, "allergens": 1, "diet": 1,
                               "fully_matched": 1}))
    D = list(pantry.find())
    print(f"users {len(U)} · products {len(P)} · recipes {len(R)} · pantry {len(D)}\n")

    print("--- İndeksler ---")
    for kol, gerekli in ((users, ("email",)), (pantry, ("user_id", "expires_at")), (products, ("parent",)),
                         (products, ("search_terms",)), (recipes, ("product_ids",)), (recipes, ("diet",)),
                         (recipes, ("course",))):
        yaz("HATA", f"{kol.name}.{'+'.join(gerekli)} indeksi var mı", [] if gerekli in indeksler(kol) else ["yok"])
    yaz("UYARI", "recipes.title indeksi var mı (yoksa liste her istekte tüm tarifleri sıralar)",
        [] if any(i[0] == "title" for i in indeksler(recipes)) else ["yok"])

    print("\n--- users ---")           # gizlilik: e-posta değil id yazılır
    yaz("HATA", "Şifresi bcrypt olmayan", [u["_id"] for u in U if not str(u.get("password_hash", "")).startswith("$2")])
    yaz("HATA", "Aynı e-posta birden fazla", sayi=len(U) - len({u.get("email") for u in U}))
    yaz("UYARI", "Adı ya da soyadı boş",
        [u["_id"] for u in U if not (u.get("first_name") or "").strip() or not (u.get("last_name") or "").strip()])
    yaz("UYARI", "E-postası doğrulanmamış hesap", sayi=sum(not u.get("email_verified") for u in U))

    print("\n--- products ---")
    S = [p for p in P.values() if p.get("selectable")]
    yaz("HATA", "Üst kategorisi olmayan ürün", [p["_id"] for p in S if p.get("parent") not in P])
    yaz("HATA", "Raf ömrü olmayan ürün",
        [p["_id"] for p in S if not p.get("always_available") and not p.get("shelf_life_days")])
    yaz("HATA", "Gluten içerebilir ama etiketi yok",
        [p["name"] for p in S if GLUTENLI.search(p["name"]) and "gluten" not in p["allergens"]])
    yaz("HATA", "Süt içerebilir ama laktoz etiketi yok",
        [p["name"] for p in S if SUTLU.search(p["name"]) and "lactose" not in p["allergens"]])
    yaz("HATA", "Hayvansal olabilir ama vegan sayılıyor",
        [p["name"] for p in S if HAYVANSAL.search(p["name"]) and not p["animal"]])
    yaz("UYARI", "Kategorisi 'Diğer'e düşen ürün", [p["name"] for p in S if p.get("parent") == "other"])

    print("\n--- recipes ---")
    yaz("HATA", "build_products.py çalışmamış tarif (alerjen bilgisi yok)", [r["_id"] for r in R if "allergens" not in r])
    yaz("HATA", "courses.py çalışmamış tarif", [r["_id"] for r in R if "course" not in r])
    yaz("HATA", "Katalogda olmayan ürüne bağlı tarif",
        [r["_id"] for r in R if any(p not in P for p in r.get("product_ids", []) + r.get("optional_product_ids", []))])
    yaz("HATA", "Aynı ürünü iki kez içeren tarif",
        [r["_id"] for r in R if len(r.get("product_ids", [])) != len(set(r.get("product_ids", [])))])
    yaz("UYARI", "Türü (course) bulunamayan tarif", [r["title"] for r in R if "course" in r and r["course"] is None])
    yaz("UYARI", "Hazırlanışı boş tarif", [r["_id"] for r in R if not r.get("instructions")])
    yaz("UYARI", "Fotoğrafı olmayan tarif", [r["_id"] for r in R if not r.get("image")])
    yaz("UYARI", "Aynı başlıklı tarif", [t for t, n in Counter(r["title"] for r in R).items() if n > 1])
    yaz("UYARI", "Tam eşleşmeyen (önerilerde HİÇ çıkmayan) tarif", sayi=sum(not r.get("fully_matched") for r in R))

    print("\n--- pantry ---")
    uid = {u["_id"] for u in U}
    yaz("HATA", "Sahibi olmayan (silinmiş kullanıcı) dolap kaydı", [d["_id"] for d in D if d["user_id"] not in uid])
    yaz("HATA", "Ürünü katalogdan silinmiş dolap kaydı", sorted({d["product_id"] for d in D if d["product_id"] not in P}))
    yaz("HATA", "Miktarı var ama 'bitti' görünen", [d["_id"] for d in D if d.get("finished") and d.get("quantity", 0) > 0])
    yaz("HATA", "Miktarı 0 ya da eksi ama bitmemiş",
        [d["_id"] for d in D if not d.get("finished") and d.get("quantity", 1) <= 0])
    yaz("HATA", "Geçersiz birim", [d["_id"] for d in D if d.get("unit", "adet") not in UNITS])
    yaz("HATA", "Taze ya da açılmış ama SKT'si yok",
        [d["_id"] for d in D if (d["storage"] == "fresh" or d.get("opened")) and not d.get("expires_at")])

    print(f"\nSonuç: {sorun['HATA']} hata türü, {sorun['UYARI']} uyarı türü.")


if __name__ == "__main__":
    main()
