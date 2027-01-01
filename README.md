# DolApp

Dolabındaki ürünleri ve son kullanma tarihlerini takip eden, elindekilerle yapılabilecek tarifleri öneren Android uygulaması. Bitirme projesi – Namık Kemal Üniversitesi Bilgisayar Mühendisliği.

**Ekip:** Zeynep · Hatice · Sude · Başak

- Mobil: Flutter (sadece Android)
- Backend: Python, FastAPI
- Veritabanı: MongoDB Atlas
- Veri: nefisyemektarifleri.com'dan scrape edilen tarifler ve onlardan çıkarılan ürün kataloğu

Veri modeli ve tüm uç noktalar: [DATA.md](DATA.md)

## Klasörler

```
backend/
  main.py              FastAPI uygulaması (tüm uç noktalar)
  scrape_recipes.py    Tarifleri siteden çekip `recipes`'a yazar
  build_products.py    Tariflerin malzemelerinden ürün kataloğunu (`products`) üretir
  text_utils.py        Malzeme satırını ürün adına çeviren kurallar (ALIASES burada)
  requirements.txt
  .env.example         .env için şablon
mobile/
  lib/
    main.dart          Uygulama girişi, tema, Türkçe dil
    config.dart        Backend adresi
    api_service.dart   Giriş, kayıt, doğrulama, tercih istekleri
    pantry_api.dart    Katalog, dolap ve uyarı istekleri
    navigation.dart    Kullanıcının durumuna göre ilk ekran
    theme.dart
    screens/           Ekranlar
```

## Backend kurulumu

1. **Python 3.13** kur. Ekipte farklı sürümler sorun çıkarıyor; 3.13'te birleşelim.
2. Paketleri kur:
   ```powershell
   cd C:\dolapp\backend
   py -3.13 -m pip install -r requirements.txt
   ```
3. `.env` oluştur: `backend\.env.example`'ı kopyala, adını `.env` yap, değerleri doldur. Değerleri ekipten özelden iste. `JWT_SECRET` herkeste aynı olmalı.
4. **Atlas erişimi:** Atlas'ta `dolapp` projesinde kendi DB kullanıcın olmalı (Database Access) ve IP adresin izinli olmalı (Network Access).
5. Çalıştır, **mutlaka `backend` klasörünün içindeyken**:
   ```powershell
   cd C:\dolapp\backend
   py -3.13 -m uvicorn main:app --reload --host 0.0.0.0
   ```
6. Swagger: http://127.0.0.1:8000/docs (`0.0.0.0` değil, `127.0.0.1`).

`.env` değişirse uvicorn'u Ctrl+C ile durdurup yeniden başlat; `--reload` sadece `.py` değişikliklerini görür.

## Mobil kurulum

1. Flutter SDK (`C:\src\flutter`, `C:\src\flutter\bin` Path'te) ve Android Studio + Flutter eklentisi.
2. Android Studio → SDK Manager: Android SDK Command-line Tools ve NDK `28.2.13676358`.
3. Device Manager'dan bir emülatör (ör. Medium Phone) oluştur ve başlat.
4. Paketler:
   ```powershell
   cd C:\dolapp\mobile
   flutter pub get
   ```
5. Backend açıkken uygulamayı Run ile başlat.

`mobile/lib/config.dart`: emülatörde `http://10.0.2.2:8000` (bilgisayarındaki backend). Gerçek telefonda bilgisayarının yerel IP'si, ör. `http://192.168.1.25:8000`; telefon ve bilgisayar aynı Wi-Fi'da olmalı.

Bir ekranı StatelessWidget'tan StatefulWidget'a çevirdiysen hot reload yetmez; uygulamayı durdurup yeniden başlat.

## Veri betikleri

Veritabanı ortak olduğu için bunları herkesin çalıştırmasına gerek yok.

```powershell
cd C:\dolapp\backend
py -3.13 scrape_recipes.py --test          # 5 tarif çeker, sadece ekrana yazar
py -3.13 scrape_recipes.py --limit 3000    # tarifleri çeker; yarıda kalırsa aynı komut kaldığı yerden devam eder
py -3.13 build_products.py                 # ürün kataloğunu tariflerden yeniden üretir, ingredient_report.csv yazar
```

Yanlış eşleşen bir malzeme için tekrar scrape etmeye gerek yok: `text_utils.py`'deki `ALIASES`'a ya da `build_products.py`'deki `CATEGORY_KEYWORDS` / `IGNORE`'a ekle, `build_products.py`'yi yeniden çalıştır.

## Çalışma düzeni

1. Her iş bir GitHub issue'su. Kendine atanmış issue'yu al.
2. Main'den güncel bir branch aç; adı `isim/issue-no-kisa-ad`:
   ```powershell
   git checkout main
   git pull
   git checkout -b sude/10-miktar
   ```
3. Çalış, commit at, push'la:
   ```powershell
   git status
   git add .
   git commit -m "Dolaba miktar alanı (#10)"
   git push -u origin sude/10-miktar
   ```
4. GitHub'da **Compare & pull request** → açıklamaya `Closes #10` yaz → Create pull request.
5. PR'ı Zeynep inceleyip birleştirir. Birleşince herkes `git checkout main` ve `git pull` yapar.
6. Uzun süren bir işteyken main değiştiyse kendi branch'ine al: `git merge main`.

Kurallar:
- Main'e doğrudan push yok.
- `.env`, `.idea/`, `.venv/`, `*.csv` commit'lenmez. Push'tan önce `git status`'a bak.
- Bir şifre yanlışlıkla GitHub'a giderse hemen Atlas'tan (ya da Gmail'den) değiştir.

## Sık karşılaşılan hatalar

| Hata | Çözüm |
|---|---|
| `Could not import module "main"` | uvicorn'u `backend` klasörünün içinden çalıştır |
| `bad auth : Authentication failed` | `.env`'deki `MONGO_URI`'de Atlas kullanıcı adı/şifresi yanlış |
| `NXDOMAIN` / bağlanamıyor | `MONGO_URI`'yi Atlas'tan yeniden kopyala; Network Access'te IP'n ekli mi bak |
| Swagger'da 401 | Authorize'a token'ı tırnaksız yapıştır |
| Uygulama "Sunucuya bağlanılamadı" | Backend açık mı, `config.dart` adresi doğru mu |
| Doğrulama maili gelmiyor | uvicorn terminaline bak: `[GELİŞTİRME]` = `.env`'de SMTP yok; `[HATA]` = uygulama şifresi yanlış. Spam'e de bak |
| Asistan her mesaja "Şu an mesajını anlayamadım" diyor | uvicorn terminalinde `[CHAT] LLM hatası` satırına bak. `GEMINI_API_KEY .env dosyasında yok` ya da `401` = `.env`'de anahtar eksik/yanlış (bkz. `.env.example`); `429` = günlük ücretsiz kullanım sınırı doldu |
| `git pull`: "untracked working tree files would be overwritten" | O dosyaları silip tekrar `git pull` |
| `requirements.txt` GitHub'da "Bin" görünüyor | Dosya UTF-16 kaydedilmiş; UTF-8 olarak kaydet |