"""Elle bakılacak kayıtları CSV'ye yazar. SADECE OKUR.

    python listele.py
"""
import csv
import os

from dotenv import load_dotenv
from pymongo import MongoClient


def yaz(dosya, basliklar, satirlar):
    with open(dosya, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(basliklar)
        w.writerows(satirlar)
    print(f"{dosya}: {len(satirlar)} satır")


def main():
    load_dotenv()
    db = MongoClient(os.getenv("MONGO_URI"), tz_aware=True)[os.getenv("DB_ADI", "dolap_app")]
    diger = db["products"].find({"parent": "other", "selectable": True}).sort("recipe_count", -1)
    yaz("diger_urunler.csv", ["urun", "kac_tarifte"], [[p["name"], p["recipe_count"]] for p in diger])
    tursuz = db["recipes"].find({"course": None}, {"title": 1}).sort("title", 1)
    yaz("tursuz_tarifler.csv", ["tarif"], [[r["title"]] for r in tursuz])


if __name__ == "__main__":
    main()
