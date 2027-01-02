"""pantry koleksiyonuna kural koyar: bozuk kayıt veritabanına giremez.

    python sema_kur.py          kurala uymayan eski kayıtları sayar
    python sema_kur.py --uygula  kuralı açar
"""
import os
import sys

from dotenv import load_dotenv
from pymongo import MongoClient

KURAL = {"$jsonSchema": {
    "bsonType": "object",
    "required": ["user_id", "product_id", "storage"],
    "properties": {
        "user_id": {"bsonType": "objectId"},
        "product_id": {"bsonType": "string", "minLength": 1},
        "storage": {"enum": ["fresh", "packaged"]},
        "quantity": {"bsonType": "number", "minimum": 0},
        "unit": {"enum": ["adet", "paket", "g", "kg", "ml", "l"]},
        "expires_at": {"bsonType": ["date", "null"]},
    },
}}


def main():
    load_dotenv()
    db = MongoClient(os.getenv("MONGO_URI"), tz_aware=True)[os.getenv("DB_ADI", "dolap_app")]
    bozuk = list(db["pantry"].find({"$nor": [KURAL]}, {"product_id": 1}))
    print(f"Kurala uymayan eski kayıt: {len(bozuk)}")
    for d in bozuk[:20]:
        print(f"  {d}")
    if "--uygula" not in sys.argv:
        print("Kural açılmadı. Açmak için: python sema_kur.py --uygula")
    elif bozuk:
        print("Önce bu kayıtları düzelt, sonra tekrar çalıştır.")
    else:
        db.command("collMod", "pantry", validator=KURAL)
        print("Kural açıldı.")


if __name__ == "__main__":
    main()
