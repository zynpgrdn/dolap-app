uvicorn main:app --reload --host 0.0.0.0 --port 8000"""Tariflerdeki malzemelerin ürün kataloğuyla ne kadar eşleştiğini raporlar (#9).

build_products.py'den SONRA çalıştırılır; onun yazdığı alanları okur.
    py -3.10 match_report.py

Ekrana özet yazar, ayrıntıyı unmatched_report.csv'ye yazar (git'e gitmez).
"""
import csv
import os
from collections import Counter

from dotenv import load_dotenv
from pymongo import MongoClient



def main():
    load_dotenv()
    db = MongoClient(os.getenv("MONGO_URI"))[os.getenv("DB_ADI", "dolap_app")]
    fields = {"title": 1, "product_ids": 1, "unmatched_names": 1, "optional_product_ids": 1,
              "optional_unmatched_names": 1}
    recipes = list(db["recipes"].find({}, fields))
    missing = sum(1 for r in recipes if "product_ids" not in r)
    if not recipes or missing:
        raise SystemExit(f"{missing} tarifte eşleşme bilgisi yok. Önce build_products.py'yi "
                         "hatasız çalıştır.")

    matched_total = sum(len(r.get("product_ids", [])) for r in recipes)
    unmatched = Counter(n for r in recipes for n in r.get("unmatched_names", []))
    unmatched_total = sum(unmatched.values())
    fully = sum(1 for r in recipes if not r.get("unmatched_names"))
    one_missing = Counter(r["unmatched_names"][0] for r in recipes
                          if len(r.get("unmatched_names", [])) == 1)

    n = len(recipes)
    all_names = matched_total + unmatched_total
    print(f"Tarif: {n}")
    print(f"Malzeme (tarif başına tekil): {all_names}, "
          f"eşleşen %{100 * matched_total / all_names:.1f}")
    print(f"Tüm malzemeleri eşleşen tarif: {fully} (%{100 * fully / n:.1f})")
    print(f"Sadece 1 malzemesi eşleşmeyen tarif: {sum(one_missing.values())}")
    print(f"Farklı eşleşmeyen ad: {len(unmatched)}")

    optional = sum(len(r.get("optional_product_ids", [])) + len(r.get("optional_unmatched_names", []))
                   for r in recipes)
    print(f"İsteğe bağlı sayılan malzeme (zorunlu değil): {optional}")

    print("\nEn sık eşleşmeyen 50 ad (kaç tarifte / kaç tarifte TEK eksik bu):")
    for name, count in unmatched.most_common(50):
        print(f"  {count:4} / {one_missing[name]:4}  {name}")

    with open("unmatched_report.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(["ad", "tarif_sayisi", "tek_eksik_oldugu_tarif"])
        for name, count in unmatched.most_common():
            w.writerow([name, count, one_missing[name]])
    print("\nTüm liste: unmatched_report.csv")


if __name__ == "__main__":
    main()