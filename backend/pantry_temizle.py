"""Dolaptaki bozuk kayıtları bulur.

    python pantry_temizle.py          sadece gösterir
    python pantry_temizle.py --uygula  siler ve düzeltir
"""
import os
import sys

from dotenv import load_dotenv
from pymongo import MongoClient

# Katalogdan kalkan ürün -> yerine geçecek ürün
YENI_URUN = {
    "fiske-pul-biber": "pul-biber",
    "dana-eti": "dana-kusbasi",
}


def main():
    load_dotenv()
    db = MongoClient(os.getenv("MONGO_URI"), tz_aware=True)[os.getenv("DB_ADI", "dolap_app")]
    uygula = "--uygula" in sys.argv
    pantry, products = db["pantry"], db["products"]
    kullanicilar = [u["_id"] for u in db["users"].find({}, {"_id": 1})]
    if not kullanicilar:
        raise SystemExit("Hiç kullanıcı bulunamadı, bir terslik var. Hiçbir şey değiştirilmedi.")

    sahipsiz = {"user_id": {"$nin": kullanicilar}}
    print(f"Sahibi silinmiş kayıt: {pantry.count_documents(sahipsiz)}")
    if uygula:
        print(f"  silindi: {pantry.delete_many(sahipsiz).deleted_count}")

    urunler = {p["_id"] for p in products.find({"selectable": True}, {"_id": 1})}
    for eski in sorted(set(pantry.distinct("product_id")) - urunler):
        yeni = YENI_URUN.get(eski)
        n = pantry.count_documents({"product_id": eski})
        if yeni not in urunler:
            print(f"Katalogda yok: {eski} ({n} kayıt) -> YENI_URUN listesine karşılığını yaz")
            continue
        print(f"Katalogda yok: {eski} ({n} kayıt) -> {yeni}")
        if uygula:
            pantry.update_many({"product_id": eski}, {"$set": {"product_id": yeni}})
            print("  düzeltildi")
    if not uygula:
        print("\nHiçbir şey değişmedi. Uygulamak için: python pantry_temizle.py --uygula")


if __name__ == "__main__":
    main()
