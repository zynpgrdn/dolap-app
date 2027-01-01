# DolApp – Mobil uygulama

Dolabındaki ürünleri ve son kullanma tarihlerini takip eden, elindekilerle yapılabilecek tarifleri öneren Android uygulaması (Flutter). Veriyi `backend/` klasöründeki FastAPI sunucusundan alır; kurulum ve çalıştırma adımları [ana README](../README.md)'de, uç noktalar [DATA.md](../DATA.md)'de.

## Ekranlar

| Ekran | Dosya | Ne yapar |
|---|---|---|
| Giriş / Kayıt / E-posta doğrulama | `login_screen`, `register_screen`, `verify_email_screen` | Hesap açma, 6 haneli kodla doğrulama |
| Tercihler | `preferences_screen` | Alerjenler (gluten, laktoz, ceviz…) ve diyet (vegan, vejetaryen) |
| Ana sayfa | `home_screen` | SKT uyarıları, Dolabım / Ürün ekle kısayolları, "Ne pişirsem?" |
| Ürün ekle (katalog) | `catalog_screen` | Kategoriye göre ürünler, Türkçe karakter duyarsız arama, miktar ve birimle ekleme |
| Dolabım | `pantry_screen` | SKT'si yakın olan üstte; Açıldı, Kullandım, Miktarı düzenle; biten ürünler en altta "Bitenler"de |
| Tarifler | `recipes_screen` | Tüm tarifler, arama |
| Tarif detayı | `recipe_detail_screen` | Dolapta olan malzemeler işaretli, alerjen/diyet uyarısı, "Yaptım" (porsiyon sorar, miktarları dolaptan düşer) |
| Ne pişirsem? | `recommendations_screen` | SKT yaklaşan / Malzemeye göre / Yanına ne? ve en fazla 3 eksik malzemeli tarifler |
| Asistan | `assistant_screen` | "Elimde yumurta ve domates var" gibi cümleyle tarif arama |
| Profil | `profile_screen` | Hesap bilgileri, tercihleri düzenleme, çıkış |

`main_shell.dart` alttaki sekme çubuğunu (Ana Sayfa, Dolabım, Tarifler, Asistan, Profil) kurar; `navigation.dart` kullanıcının durumuna göre (giriş yapılmamış, e-posta doğrulanmamış, tercihler seçilmemiş) ilk ekranı seçer.

## Kod düzeni

```
lib/
  main.dart            Uygulama girişi, tema, Türkçe dil
  config.dart          Backend adresi (apiBaseUrl)
  api_service.dart     Giriş, kayıt, doğrulama, tercih istekleri; token saklama
  pantry_api.dart      Katalog, dolap, SKT uyarıları, "Kullandım", "Yaptım"
  recipes_api.dart     Tarif listesi, detay, öneriler
  chat_service.dart    Asistan (/chat)
  quantity_input.dart  Miktar + birim giriş alanı
  validators.dart      Form doğrulama (e-posta, şifre)
  theme.dart           Renkler
  screens/             Yukarıdaki ekranlar
```

Giriş token'ı `flutter_secure_storage` ile telefonda saklanır. Diğer paketler: `http` (istekler), `url_launcher` (tarifin kaynak sayfası).

## Çalıştırma (kısaca)

1. Backend'i başlat: `backend` klasöründe `uvicorn main:app --reload`.
2. Android emülatörünü aç (Device Manager → ▶).
3. Bu klasörde: `flutter pub get`, sonra `flutter run -d emulator-5554`. Windows/Chrome/Edge seçme; uygulama sadece Android için.

`lib/config.dart`: emülatörde `http://10.0.2.2:8000`. Gerçek telefonda bilgisayarın yerel IP'si (ör. `http://192.168.1.25:8000`) yazılır, telefon ve bilgisayar aynı Wi-Fi'da olmalı ve backend `--host 0.0.0.0` ile başlatılmalı.