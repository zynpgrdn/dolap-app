"""Başlığı, malzemesi ve yapılışı birebir aynı olan tarifleri bulur, birini bırakır.

    python tekrar_tarif.py          sadece gösterir
    python tekrar_tarif.py --uygula  fazlaları siler
"""
import os
import sys
from datetime import datetime, timezone

from dotenv import load_dotenv
from pymongo import MongoClient

from text_utils import tr_lower


def sade(metin):
    return " ".join(tr_lower(metin or "").split())


def main():
    load_dotenv()
    db = MongoClient(os.getenv("MONGO_URI"), tz_aware=True)[os.getenv("DB_ADI", "dolap_app")]
    recipes = db["recipes"]
    gorulen, fazla = set(), []
    alanlar = {"title": 1, "raw_ingredients": 1, "instructions": 1, "url": 1}
    for r in recipes.find({}, alanlar).sort("_id", 1):
        anahtar = (sade(r["title"]), tuple(sade(x) for x in r.get("raw_ingredients") or []),
                   tuple(sade(x) for x in r.get("instructions") or []))
        if anahtar in gorulen:
            fazla.append(r)
            print(f"  {r['title']}  ({r['_id']})")
        gorulen.add(anahtar)
    print(f"Birebir aynı fazla tarif: {len(fazla)}")
    if "--uygula" in sys.argv and fazla:
        for r in fazla:   # scrape_recipes.py tekrar çalışırsa bu adresleri yeniden çekmesin
            if r.get("url"):
                db["scrape_skipped"].update_one({"_id": r["url"]}, {"$set": {"at": datetime.now(timezone.utc)}},
                                                upsert=True)
        print(f"Silindi: {recipes.delete_many({'_id': {'$in': [r['_id'] for r in fazla]}}).deleted_count}")
    elif fazla:
        print("Hiçbir şey silinmedi. Uygulamak için: python tekrar_tarif.py --uygula")


if __name__ == "__main__":
    main()
