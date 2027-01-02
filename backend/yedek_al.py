"""Veritabanının yedeğini alır ya da bir yedeği geri yükler.

    python yedek_al.py                                   yedek alır
    python yedek_al.py yukle yedek/2027-01-02_1630 pantry   sadece pantry'yi geri yükler
"""
import os
import sys
from datetime import datetime
from pathlib import Path

from bson import json_util
from dotenv import load_dotenv
from pymongo import MongoClient

KOLEKSIYONLAR = ["users", "products", "recipes", "pantry", "scrape_skipped"]


def baglan():
    load_dotenv()
    return MongoClient(os.getenv("MONGO_URI"), tz_aware=True)[os.getenv("DB_ADI", "dolap_app")]


def al(db):
    klasor = Path("yedek") / datetime.now().strftime("%Y-%m-%d_%H%M")
    klasor.mkdir(parents=True, exist_ok=True)
    for ad in KOLEKSIYONLAR:
        kayitlar = list(db[ad].find())
        (klasor / f"{ad}.json").write_text(json_util.dumps(kayitlar, ensure_ascii=False), encoding="utf-8")
        print(f"{ad}: {len(kayitlar)} kayıt")
    print(f"Yedek hazır: {klasor}")


def yukle(db, klasor, ad):
    kayitlar = json_util.loads((Path(klasor) / f"{ad}.json").read_text(encoding="utf-8"))
    if not kayitlar:
        raise SystemExit("Yedek dosyası boş, hiçbir şey değiştirilmedi.")
    cevap = input(f"{ad} silinip yedekteki {len(kayitlar)} kayıt yazılacak. Emin misin? (evet): ")
    if cevap.strip().lower() != "evet":
        raise SystemExit("Vazgeçildi.")
    db[ad].delete_many({})
    db[ad].insert_many(kayitlar)
    print("Geri yüklendi.")


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "yukle":
        yukle(baglan(), sys.argv[2], sys.argv[3])
    elif len(sys.argv) == 1:
        al(baglan())
    else:
        raise SystemExit(__doc__)
