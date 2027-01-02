# DolApp – Veri modeli ve uç noktalar

Veritabanı: MongoDB Atlas, `dolapp` projesi, `dolap_app` veritabanı. Bütün ekip aynı veritabanını kullanır.

## Koleksiyonlar

| Koleksiyon | Ne tutar | Kim yazar |
|---|---|---|
| `users` | Kullanıcılar, alerjen ve diyet tercihleri | `/register`, `/verify-email`, `/me/preferences` |
| `products` | Ürün kataloğu: 16 kategori, 5 alt grup ve yaklaşık 1.000 ürün | `build_products.py` |
| `recipes` | Scrape edilen tarifler (~10.000) | `scrape_recipes.py`, `build_products.py` |
| `pantry` | Kullanıcıların dolabındaki ürünler | `/pantry` uç noktaları |
| `scrape_skipped` | Tekrar çekilmeyecek tarif adresleri | `scrape_recipes.py`, `tekrar_tarif.py` |
| `login_attempts` | Hatalı giriş sayacı (geçici, 1 gün sonra silinir) | `/login`, `/reset-password` |
| `daily_menus` | Kullanıcının her gün için seçilmiş üç yemeği (U21), 30 günden eskisi silinir | `/menu` |

### Koleksiyonlar arası bağlantılar

| Alan | Neye bağlı |
|---|---|
| `pantry.user_id` | `users._id` |
| `daily_menus.user_id` | `users._id` |
| `daily_menus.recipe_ids` | `recipes._id` |
| `pantry.product_id` | `products._id` |
| `products.parent` | `products._id` (kategori ya da alt grup) |
| `recipes.product_ids`, `recipes.optional_product_ids` | `products._id` |

MongoDB bu bağlantıları kendisi denetlemez. Bu yüzden hesap silinince dolabı ve menüleri de kod siler (`/me/delete`), kopuk kayıt kalıp kalmadığı da `db_kontrol.py` ile kontrol edilir.

### İndeksler

| Koleksiyon | İndeks | Ne için |
|---|---|---|
| `users` | `email` (tekil) | Aynı e-postayla ikinci hesap açılamaz |
| `login_attempts` | `last_at` (TTL, 24 saat) | Eski sayaçlar kendiliğinden silinir |
| `products` | `parent`, `search_terms` | Kategoriye göre listeleme ve arama |
| `pantry` | `user_id` + `expires_at` | Bir kullanıcının dolabını SKT sırasıyla getirmek |
| `daily_menus` | `user_id` + `date` (tekil) | Bir kullanıcının bir günü için tek menü |
| `recipes` | `title` + `_id` | Tarif listesini hep aynı sırayla sayfalamak |
| `recipes` | `product_ids`, `diet`, `course` | Öneriler ve süzme |

### `users`

```js
{
  "_id": ObjectId("..."),
  "first_name": "Zeynep",
  "last_name": "Öğreden",
  "email": "ornek@gmail.com",
  "password_hash": "$2b$12$...",
  "email_verified": true,
  "verification": { "code_hash": "...", "expires_at": "...", "attempts": 0, "last_sent_at": "..." },
  "allergens": ["gluten", "walnut"],
  "diet": "vegetarian",
  "preferences_completed": true,
  "created_at": "2026-11-24T13:05:00Z"
}
```

- `email` küçük harfe çevrilerek kaydedilir ve tekildir.
- `password_hash`: bcrypt. Şifrenin kendisi hiçbir yerde tutulmaz.
- `verification` sadece e-posta doğrulanana kadar vardır. Kod HMAC-SHA256 ile saklanır, 10 dakika geçerlidir, en fazla 5 deneme hakkı vardır, yeni kod için 60 saniye beklenir.
- `password_reset`: şifre sıfırlama istendiğinde eklenir, şifre değişince silinir. Yapısı ve kuralları `verification` ile aynıdır.
- `allergens`: `gluten`, `lactose`, `egg`, `fish`, `shellfish`, `peanut`, `almond`, `hazelnut`, `walnut`, `sesame`, `soy`
- `diet`: `none` (hepsini yer), `vegetarian`, `vegan`. Tercih ekranı geçilene kadar `null`.

### `products`

Kategoriler ve ürünler aynı koleksiyonda, bir ağaç olarak durur: kategori → (alt grup) → ürün.

```js
{
  "_id": "kasar-peyniri",
  "name": "Kaşar peyniri",
  "parent": "cheese",
  "selectable": true,
  "category": "dairy",
  "group": "Peynir",
  "storage": "packaged",
  "shelf_life_days": 7,
  "allergens": ["lactose"],
  "animal": ["dairy"],
  "always_available": false,
  "synonyms": ["kaşar", "rendelenmiş kaşar"],
  "search_terms": ["kaşar peyniri", "kaşar", "rendelenmiş kaşar"],
  "recipe_count": 412
}
```

| Alan | Anlamı |
|---|---|
| `_id` | Türkçe karaktersiz ad (`Buğday unu` → `bugday-unu`) |
| `parent` | Bir üstü: kategori ya da alt grup id'si. Kategorilerde `null` |
| `selectable` | `true` = ürün (dolaba eklenebilir), `false` = kategori / alt grup |
| `category` | En üstteki kategori: `meat`, `seafood`, `dairy`, `breakfast`, `vegetables`, `fruits`, `grains`, `bakery`, `nuts`, `oils`, `spices`, `sauces`, `baking`, `drinks`, `other`, `basics` |
| `group` | Alt grup adı (`Tavuk`, `Kırmızı Et`, `Peynir`, `Bitki sütü`, `Yeşillik`) ya da `null` |
| `storage` | `fresh`: SKT alış tarihinden başlar. `packaged`: SKT "Açıldı"ya basılınca başlar |
| `shelf_life_days` | Taze üründe alındıktan, paketlide açıldıktan sonra kaç gün dayanır |
| `allergens` | Kategoriden gelenler + addan bulunanlar (ör. `dairy` → `lactose`) |
| `animal` | `meat`, `fish`, `dairy`, `egg`, `honey`. Vejetaryen `meat` ve `fish`'i, vegan hepsini eler |
| `always_available` | Tuz ve su: her zaman var sayılır, katalogda gösterilmez |
| `featured` | `true`: en az 5 tarifte geçen popüler ürün, kategori sayfasında görünür. `false`: 2–4 tarifte geçen nadir ürün, sadece aramada çıkar |
| `search_terms` | Tariflerde bu ürünün geçtiği yazımlar |
| `recipe_count` | Kaç tarifte geçtiği |

Kategori kayıtlarında ayrıca `emoji`, `order` (katalogdaki sırası) ve `hidden` (`basics` için `true`) vardır.

### `recipes`

```js
{
  "_id": "mercimek-corbasi-tarifi",
  "url": "https://www.nefisyemektarifleri.com/mercimek-corbasi-tarifi/",
  "title": "Mercimek Çorbası",
  "category": "Çorba Tarifleri",
  "image": "https://...jpg",
  "servings": "4",
  "raw_ingredients": ["1 su bardağı kırmızı mercimek", "1 adet kuru soğan", "Tuz"],
  "ingredient_names": ["kırmızı mercimek", "soğan", "tuz"],
  "instructions": ["Mercimeği yıkayın.", "..."],
  "scraped_at": "2026-11-24T18:10:00Z"
}
```

- `raw_ingredients`: sitedeki malzeme satırları, olduğu gibi. Ekranda bunlar gösterilir.
- `ingredient_names`: `build_products.py`'nin her satırdan çıkardığı ürün adları. Bir ad ürün olarak katalogdaysa ürünün `_id`'si = `slugify(ad)` (ör. `kırmızı mercimek` → `kirmizi-mercimek`).
- `product_ids`: katalogda eşleşen ürünlerin id'leri. Genel adlar ("tavuk", "et", "peynir", "balık") ürün değil kategori id'si olarak yazılır (`chicken`, `red-meat`, `cheese`, `seafood`): o kategorideki herhangi bir ürün dolaptaysa karşılanmış sayılır. `unmatched_names`: katalogda olmayan malzemeler. `fully_matched`: zorunlu malzemelerin hepsi eşleştiyse `true`.
- `optional_product_ids`, `optional_unmatched_names`: isteğe bağlı malzemeler ("isteğe bağlı", "süslemek için", "üzeri için", "varsa" yazan satırlar ve "Üzeri için:" gibi başlıkların altındakiler). Öneride dolapta olmaları gerekmez; alerjen ve diyet hesabına yine dahildir.
- `allergens`: tüm malzemelerin alerjenleri. Katalogda olmayan malzemelerinki de adından bulunur.
- `animal`: `meat`, `fish`, `dairy`, `egg`, `honey`.
- `diet`: tarifi yiyebilecek en kısıtlı beslenme. Et/balık varsa `none`, süt/yumurta/bal varsa `vegetarian`, yoksa `vegan`. Kullanıcı vegan ise sadece `vegan`; vejetaryen ise `vegan` ve `vegetarian` tarifler uygundur.
- `course`: tarifin türü (#8). `courses.py` sırayla `category`'ye, başlığa, malzemelere ve ek kelime listesine (`EXTRA_KEYWORDS`) bakarak yazar; bulunamazsa `null`.

| `course` | Ekranda |
|---|---|
| `main` | Ana yemek |
| `soup` | Çorba |
| `salad` | Salata |
| `side` | Pilav / Makarna |
| `meze` | Meze / Zeytinyağlı |
| `pastry` | Hamur işi |
| `dessert` | Tatlı |
| `breakfast` | Kahvaltılık |
| `drink` | İçecek |
| `basics` | Ev yapımı temel (salça, sos, salamura). Yanına yemek önerilmez |

"Yanına ne yapsam" modunda seçilen tarifin türüne göre önerilecek türler (öncelik sırasıyla). Kodda: `courses.py` → `COURSE_PAIRS`.

| Seçilen | Yanına |
|---|---|
| Ana yemek | çorba, salata, pilav/makarna, meze |
| Çorba | ana yemek, salata, hamur işi |
| Pilav / Makarna | ana yemek, salata |
| Salata | ana yemek, çorba, hamur işi |
| Meze | ana yemek, salata |
| Hamur işi | çorba, salata, içecek |
| Kahvaltılık | hamur işi, içecek |
| Tatlı | içecek |
| İçecek | tatlı, hamur işi |

### `pantry`

```js
{
  "_id": ObjectId("..."),
  "user_id": ObjectId("..."),
  "product_id": "sut",
  "storage": "packaged",
  "purchased_at": "2026-11-24T00:00:00Z",
  "opened": true,
  "opened_at": "2026-11-25T00:00:00Z",
  "frozen": false,
  "expires_at": "2026-11-28T00:00:00Z",
  "quantity": 1.5,           // elde kalan miktar
  "unit": "l",               // adet | paket | g | kg | ml | l
  "added_at": "2026-11-24T18:42:00Z",
  "finished": true,          // sadece biten ürünlerde
  "finished_at": "2026-11-27T19:10:00Z"
}
```

**Şema kuralı:** Bozuk kayıt veritabanına giremez, MongoDB reddeder (`sema_kur.py`).

| Alan | Kural |
|---|---|
| `user_id` | zorunlu, `ObjectId` |
| `product_id` | zorunlu, boş olamaz |
| `storage` | zorunlu, `fresh` ya da `packaged` |
| `quantity` | sayı, eksi olamaz |
| `unit` | `adet`, `paket`, `g`, `kg`, `ml`, `l` |
| `expires_at` | tarih ya da `null` |

SKT (`expires_at`) kuralları:
- **Taze ürün:** alış tarihi + `shelf_life_days`.
- **Paketli ürün:** açılmadan `null` (SKT başlamaz). "Açıldı" → açılış günü + `shelf_life_days`.
- **Dondurucu** (sadece `meat` ve `seafood`): alış tarihi + 90 gün. "Çözdür" → o gün + `shelf_life_days`.
- **Uyarı:** 2 gün veya daha az kaldıysa "yaklaşıyor", geçtiyse "geçmiş". Günler Türkiye saatine göre hesaplanır.

Miktar kuralları (#4 kararı, #17'de güncellendi):
- Ürün eklenirken miktar ve birim girilir. Varsayılan: et ve balıkta 500 g, diğerlerinde 1 adet.
- "Yaptım" (#17): kullanıcı tarifin ne kadarını yaptığını seçer (yarım, tam, 1,5 / 2 / 3 katı); tarif satırlarındaki miktarlar (`amounts.py`) o oranda dolaptan otomatik düşülür. Ölçüler tahminidir: 1 su bardağı = 200 ml, un için 1 ml ≈ 0,6 g, 1 paket un = 1 kg, 1 yumurta ≈ 55 g gibi. Miktarı yazmayan ya da birimi çevrilemeyen ürünler düşülmez, kullanıcıya listelenir.
- "Kullandım" ile miktar elle de düşülebilir.
- Miktar 0'a inen ürün silinmez: `finished: true` olur ve Dolabım'ın altında "Bitenler"de görünür. Bitenler önerilerde, SKT uyarılarında ve "Yaptım"da sayılmaz. Aynı ürün yeniden eklenince eski "bitti" kaydı silinir.
- "Miktarı düzenle" elde kalanı ve birimi düzeltir. Miktar alanı olmadan eklenmiş eski kayıtlar "1 adet" sayılır.

### `login_attempts`

```js
{ "_id": "ornek@gmail.com", "fails": 3, "last_at": "2027-01-02T13:00:00Z", "locked_until": "..." }
```

5 hatalı şifreden sonra o e-postayla giriş 5 dakika kilitlenir (429). Kayıtlı olmayan e-postalar da sayılır; böylece bir adresin kayıtlı olup olmadığı buradan anlaşılmaz. Doğru girişte ya da şifre sıfırlanınca kayıt silinir.

## Veritabanı scriptleri

`backend` klasöründe çalıştırılır. Veritabanı ortak olduğu için yazanlardan önce ekibe haber verilir.

| Script | Ne yapar | Veritabanına yazar mı |
|---|---|---|
| `db_kontrol.py` | Hatalı ve eksik kayıtları sayar | Hayır |
| `yedek_al.py` | Koleksiyonları `yedek/` klasörüne indirir (`login_attempts` hariç) | Sadece `yukle` ile |
| `build_products.py` | Ürün kataloğunu ve tariflerin malzeme, alerjen, diyet bilgisini yeniden kurar | Evet. `--deneme` ile hayır |
| `courses.py` | Tariflerin türünü yazar | Evet |
| `match_report.py` | Katalogla eşleşmeyen malzemeleri listeler | Hayır |
| `listele.py` | "Diğer"deki ürünleri ve türü olmayan tarifleri listeler | Hayır |
| `pantry_temizle.py` | Sahibi ya da ürünü kalmamış dolap kayıtlarını bulur | Sadece `--uygula` ile |
| `tekrar_tarif.py` | Birebir aynı tarifleri bulur | Sadece `--uygula` ile |
| `sema_kur.py` | `pantry` şema kuralını açar | Sadece `--uygula` ile |

Kurallar değişince sıra: `yedek_al.py` → `build_products.py` → `courses.py` → `pantry_temizle.py` → `db_kontrol.py`.

## Uç noktalar

Backend çalışırken hepsi Swagger'da denenebilir: http://127.0.0.1:8000/docs. 🔒 olanlar `Authorization: Bearer <token>` ister. Token `/login` veya `/register`'dan gelir, 30 gün geçerlidir. Hata cevapları `{"detail": "Türkçe mesaj"}` şeklindedir.

### Hesap

| Yöntem | Yol | 🔒 | Gönderilen | Dönen |
|---|---|---|---|---|
| GET | `/` | | – | `{"status": "ok"}` |
| POST | `/register` | | `first_name, last_name, email, password` | `{token, user}` (201); kod e-postayla gider |
| POST | `/login` | | `email, password` | `{token, user}` |
| POST | `/forgot-password` | | `email` | `{message}`; e-posta kayıtlıysa kod gider, cevap her durumda aynıdır |
| POST | `/reset-password` | | `email, code, new_password` | `{token, user}` |
| GET | `/me` | 🔒 | – | `user` |
| POST | `/verify-email` | 🔒 | `code` (6 hane) | `user` |
| POST | `/resend-code` | 🔒 | – | `{message}` (60 sn bekleme) |
| PUT | `/me/preferences` | 🔒 | `allergens: [..], diet` | `user` |
| POST | `/me/delete` | 🔒 | `password` | `{message}`; hesap ve dolabı kalıcı silinir |

`user` = `{id, first_name, last_name, email, email_verified, allergens, diet, preferences_completed}`

### Katalog ve dolap

Dolap ve SKT uyarısı uç noktaları doğrulanmış e-posta ister, yoksa 403 döner.

| Yöntem | Yol | 🔒 | Gönderilen | Dönen |
|---|---|---|---|---|
| GET | `/catalog` | | – | `{categories: [{id, name, emoji}], products: [{id, name, category, group, storage, shelf_life_days, featured}]}` |
| GET | `/pantry` | 🔒 | – | `[item]`, SKT'si en yakın en üstte |
| POST | `/pantry` | 🔒 | `product_id`, `purchased_at?` (YYYY-MM-DD), `opened?`, `frozen?`, `quantity?` (varsayılan 1), `unit?` (varsayılan `adet`) | `item` (201) |
| POST | `/pantry/{id}/open` | 🔒 | – | `item` |
| POST | `/pantry/{id}/thaw` | 🔒 | – | `item` |
| POST | `/pantry/{id}/use` | 🔒 | `amount` (ürünün kendi biriminde) | `{finished, item}`. Hepsi kullanıldıysa `finished: true`, ürün "Bitenler"e geçer |
| PUT | `/pantry/{id}/quantity` | 🔒 | `quantity`, `unit` | `item` |
| DELETE | `/pantry/{id}` | 🔒 | – | boş (204) |
| GET | `/alerts` | 🔒 | – | `{expired: [item], expiring_soon: [item]}` |

`item` = `{id, product_id, name, category, storage, purchased_at, opened, opened_at, frozen, expires_at, days_left, expired, expiring_soon, quantity, unit, quantity_text, finished, finished_at}`. `GET /pantry` bitenleri en sonda döndürür. `quantity_text` ekranda gösterilecek hazır metindir: `"1,5 L"`, `"6 adet"`. `days_left` açılmamış paketli üründe `null`.

### Tarifler (#2)

| Yöntem | Yol | 🔒 | Gönderilen | Dönen |
|---|---|---|---|---|
| GET | `/recipes` | (🔒) | `q?`, `page?` (1'den), `limit?` (en çok 50), `course?` (`soup` gibi), `owned?` (`true`: sadece dolaptakilerle yapılabilenler, 🔒 gerekir) | `{items: [{id, title, image, category, course, missing?: [{id, name}] ya da null}], page, total, has_more}` |
| GET | `/recipes/{id}` | (🔒) | – | `{id, title, image, category, course, servings, source_url, ingredients, products: [{id, name, always_available, is_group, optional, in_pantry}], instructions, warnings: [metin]}` |
| POST | `/recipes/{id}/cooked` | 🔒 | `portion` (0,5 · 1 · 1,5 · 2 · 3) | `{portion, deducted: [{name, used_text, left_text}], finished: [ad], skipped: [{name, reason}]}` |
| GET | `/recommendations` | 🔒 | `mode` (`expiring` · `ingredient` + `product_id` · `side` + `recipe_id`), `missing_max?` (0–3, varsayılan 0) | `{mode, total, items: [{id, title, image, category, course, soonest_days, soonest_product, missing: [{id, name}]}]}` (en çok 30) |

Tarif detayında dolapta olanlar `products[].in_pantry` ile gelir (giriş yapılmışsa); backend bunu aşağıdaki kurallarla hesaplar. `always_available: true` olanlar (tuz, su) her zaman var sayılır. `is_group: true` olanlar bir kategoridir (ör. `chicken`); dolapta `category` ya da `parent`'ı bu id olan herhangi bir ürün varsa karşılanmış sayılır.

Öneriler (#11, #12): sadece zorunlu malzemelerinin hepsi dolapta olan tarifler gelir; kullanıcının alerjenleri ve diyeti süzülür. `soonest_product` tarifte kullanılan, SKT'si en yakın dolap ürününün adıdır (ör. `"Süt"`), `soonest_days` ona kalan gündür (`null`: açılmamış paketli). `side` modunda türü belli olmayan ya da `basics` (salça, sos) olan tarif seçilirse 400 ve açıklayıcı bir mesaj döner.

`/recipes` listesi kullanıcının tercihine göre süzülmez (göz atmak için), ama alerjen bilgisi henüz hesaplanmamış tarifler hiç gösterilmez. U19: `course` türe göre süzer (bilinmeyen tür 400). Giriş yapılmışsa her tarifte `missing` gelir (boşsa hepsi dolapta; tarifin malzeme eşleşmesi eksikse `null`). `owned=true` sadece bütün zorunlu malzemeleri dolapta (ya da her evde var sayılan) ve eşleşmesi tam olan tarifleri getirir, `basics` türünü (salça, sos) tür seçilmediyse getirmez; giriş yoksa 401. `/recipes/{id}` giriş yapılmışsa (🔒 isteğe bağlı) dolap durumunu (`in_pantry`) ve `warnings`'i doldurur: tarif kullanıcının alerjenine ya da diyetine uymuyorsa ekranda kırmızı kutuda gösterilecek metinler, ör. `"Ceviz içeriyor (Ceviz içi)"`, `"Vegan değil: hayvansal ürün içeriyor (Bal, Tavuk göğsü)"`. Uymuyorsa boş liste.

En fazla 3 eksik (#23): `missing_max=1..3` ile zorunlu malzemelerinden en fazla o kadarı dolapta olmayan tarifler de gelir. Her öneride `missing` eksik zorunlu malzemelerdir (boşsa hepsi dolapta). Sıralama: önce eksiği az olanlar, sonra SKT'si yakın ürünü kullananlar. Her evde var sayılan ürünler (tuz, su) eksik sayılmaz. Uygulamada Öneri ekranındaki "En fazla 3 eksik" bölümü bunu kullanır.

"Yaptım" (#17): `POST /recipes/{id}/cooked`. Her tarif ürünü için dolapta SKT'si en yakın kayıttan düşülür; o yetmezse aynı ürünün sıradaki kaydından devam edilir (1 L + 1 L süt, tarif 1,5 L → ilki biter, ikincide 0,5 L kalır). Grup ürünleri de sayılır (tarif "peynir" istiyor → kaşardan düşülür). Aynı ürün tarifte iki satırda geçse bile ("tavuk" + "tavuk eti") bir kez sayılır. İsteğe bağlı malzemeler düşülmez.

Miktarlar `amounts.py` ile tarif satırından okunur ve dolaptaki birime tahmini çevrilir: `"2 su bardağı un"` → 400 ml → 240 g → 0,24 paket. Okunan biçimler: `1,5` · `1/2` · `½` · `1 ½` · `1 1/2` · `2-3` · `yarım` · `1 buçuk`; ölçüler su/çay bardağı, yemek/çorba/tatlı/çay kaşığı, kase, fincan, L, ml, kg, g, adet, paket, diş, demet, tutam, avuç. "Tepeleme" kaşık 1,5 kat sayılır; "silme", "büyük", "orta boy" gibi sözcükler atlanır. Miktarı yazmayan ya da birimi çevrilemeyen satırlar `skipped`'te neden ile döner.

### Günün menüsü (U21)

| Yöntem | Yol | 🔒 | Gönderilen | Dönen |
|---|---|---|---|---|
| GET | `/menu` | 🔒 | `days?` (1–14, varsayılan 7) | `{days: [{date: "2027-01-02", weekday: 1-7 (1 Pazartesi), dishes: [{id, title, image, category, course, missing: [{id, name}]}]}]}` |

Bugünden başlayarak her gün için üç yemek: çorba, ana yemek ve yanına bir şey (pilav/makarna, salata ya da meze; günden güne değişir). Her türden, kullanıcının alerjen ve diyetine uyan ve malzemeleri tam eşleşmiş tarifler arasından eksiği en az olan, eşitse SKT'si en yakın dolap ürününü kullanan seçilir. Bir tarif 7 gün içinde iki kez seçilmez. Seçilen menü `daily_menus`'e kullanıcı ve gün için yazılır, böylece her açılışta değişmez; dolap değişse de menü aynı kalır, sadece `missing` yeniden hesaplanır. Alerjen ya da diyet değişince bugünün ve sonraki günlerin menüsü yeniden seçilir. Bir türden uygun tarif yoksa o gün üçten az yemek gelebilir.

### Asistan (#14, #18)

| Yöntem | Yol | 🔒 | Gönderilen | Dönen |
|---|---|---|---|---|
| POST | `/chat` | 🔒 | `message` (1–500 karakter) | `{reply, recipes: [{id, title, image, category, course, course_name, can_make, missing: [ad], note}], understood: {dishes, ingredients, unknown}}` (en çok 5 tarif) |

Akış (`backend/chatbot.py`):
1. Yapay zekâ (Gemini, isteğe bağlı Groq) cümleden **sadece** yemek ve malzeme adlarını JSON olarak çıkarır: `"Elimde yumurta ve domates var"` → `{"dishes": [], "ingredients": ["yumurta", "domates"]}`. Tarif önermez, cevap yazmaz; bu yüzden uydurma tarif ya da bilgi veremez.
2. Malzeme adları ürün kataloğuyla eşleştirilir (`"tavuk"` → `chicken` grubu). Tanınmayanlar `understood.unknown`'da döner.
3. Tarifler veritabanından bulunur; alerjen ve diyet filtresi kodda uygulanır, alerjen bilgisi hesaplanmamış tarifler gösterilmez.
   - Malzeme yazıldıysa: dolaptakiler + yazılanlarla eksiksiz yapılabilenler, SKT'si yaklaşanı kullananlar önce. Yoksa bu malzemeleri içeren, eksiği az olanlar.
   - Yemek adı yazıldıysa: o yemeğin tarifleri, malzemesi tamam olanlar önce.
4. `reply` metni de kodda yazılır. `can_make: true` = tüm malzemeler dolapta; `missing` eksikler; `note` kartta gösterilecek kısa açıklama.

Anahtar `.env`'de `GEMINI_API_KEY` (bkz. `backend/.env.example`). Yapay zekâya ulaşılamazsa `reply` "Şu an mesajını anlayamadım…" olur, gerçek sebep uvicorn terminalinde `[CHAT] LLM hatası` satırında yazar.****