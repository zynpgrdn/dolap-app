import 'package:flutter/material.dart';

import '../theme.dart';
import 'food_art.dart';

/// Dolabım ve Ürün ekle ekranlarının ortak görsel kuralları (U06).

/// Katalog kategorilerinin (build_products.py → CATEGORIES) rengi, emojisi ve çizimi.
class CategoryLook {
  final Color color;
  final String emoji;
  final String? art; // assets/cizimler/food/<art>.svg varsa
  const CategoryLook(this.color, this.emoji, [this.art]);

  static const _fallback = CategoryLook(AppColors.surfaceWarm, '🛒');

  static const _byId = <String, CategoryLook>{
    'vegetables': CategoryLook(Color(0xFFE2F2C4), '🥕', 'carrot'),
    'greens': CategoryLook(Color(0xFFE2F2C4), '🥬', 'spinach'),
    'fruits': CategoryLook(Color(0xFFDDEFCB), '🍎', 'apple'),
    'dairy': CategoryLook(Color(0xFFFFE9A8), '🥛', 'milk'),
    'cheese': CategoryLook(Color(0xFFFFE9A8), '🧀', 'cheese'),
    'plant-milk': CategoryLook(Color(0xFFFFE9A8), '🥛', 'milk'),
    'meat': CategoryLook(Color(0xFFFFD9C7), '🍗'),
    'chicken': CategoryLook(Color(0xFFFFD9C7), '🍗'),
    'red-meat': CategoryLook(Color(0xFFFFD9C7), '🥩'),
    'seafood': CategoryLook(Color(0xFFCFE8F3), '🐟'),
    'breakfast': CategoryLook(Color(0xFFFFE3B0), '🍳', 'egg'),
    'bakery': CategoryLook(Color(0xFFF7E0C0), '🍞'),
    'grains': CategoryLook(Color(0xFFF1E8D2), '🌾'),
    'nuts': CategoryLook(Color(0xFFF7E0C0), '🥜'),
    'oils': CategoryLook(Color(0xFFE2F2C4), '🫒'),
    'spices': CategoryLook(Color(0xFFFFDCD3), '🌶️'),
    'sauces': CategoryLook(Color(0xFFFFD9C7), '🥫'),
    'baking': CategoryLook(Color(0xFFFFDCE6), '🧁'),
    'drinks': CategoryLook(Color(0xFFFFF0B3), '🥤'),
    'other': CategoryLook(AppColors.surfaceWarm, '🧺'),
  };

  static CategoryLook of(String? id) => _byId[id] ?? _fallback;
}

/// Ürünün resmi: ürünün kendi çizimi varsa o (domates, süt...), yoksa kategorinin emojisi.
/// [categoryEmoji] katalogdan gelirse (Ürün ekle) onu kullanır.
class ProductArt extends StatelessWidget {
  final String name;
  final String? categoryId;
  final String? categoryEmoji;
  final double size;
  const ProductArt({super.key, required this.name, this.categoryId, this.categoryEmoji, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final art = FoodArt.forProduct(name);
    if (art != null) return FoodArt(art, size: size);
    final emoji = (categoryEmoji?.isNotEmpty ?? false) ? categoryEmoji! : CategoryLook.of(categoryId).emoji;
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: Center(child: Text(emoji, style: TextStyle(fontSize: size * 0.72, height: 1))),
      ),
    );
  }
}

/// Dolaptaki ürünün SKT durumuna göre renkleri ve yazısı.
class ExpiryLook {
  final Color boxColor; // resmin arkasındaki kutu
  final Color textColor; // "2 gün kaldı" yazısı
  final String text;
  const ExpiryLook(this.boxColor, this.textColor, this.text);

  static const _blueBox = Color(0xFFCFE8F3);
  static const _blueInk = Color(0xFF14506B);

  static ExpiryLook of(Map<String, dynamic> item) {
    final days = item['days_left'] as int?;
    if (item['frozen'] == true) {
      return ExpiryLook(_blueBox, _blueInk, days == null ? 'Dondurucuda' : 'Dondurucuda · $days gün kaldı');
    }
    if (days == null) return const ExpiryLook(AppColors.successSoft, AppColors.primaryDark, 'Henüz açılmadı');
    if (days < 0) return ExpiryLook(AppColors.dangerSoft, AppColors.dangerDark, 'Süresi ${-days} gün önce geçti');
    if (days == 0) return const ExpiryLook(AppColors.dangerSoft, AppColors.dangerDark, 'Bugün son gün');
    if (item['expiring_soon'] == true) {
      return ExpiryLook(
          AppColors.warningSoft, const Color(0xFF8A4300), days == 1 ? 'Yarın son gün' : '$days gün kaldı');
    }
    return ExpiryLook(AppColors.successSoft, AppColors.primaryDark, '$days gün kaldı');
  }

  /// "Önce bunları kullan" bölümüne girer mi: süresi geçmiş ya da yaklaşıyor (dondurucu hariç).
  static bool urgent(Map<String, dynamic> item) =>
      item['frozen'] != true && (item['expired'] == true || item['expiring_soon'] == true);
}

/// Kartın sağındaki küçük düğme: "Açıldı", "Çözdür", "Yeniden aldım".
class PillButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final Color background;
  const PillButton({super.key, required this.label, required this.onPressed, this.background = const Color(0xFFE6EFE3)});

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      backgroundColor: background,
      foregroundColor: AppColors.primaryDark,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontFamily: AppTheme.fontFamily, fontSize: 14, fontWeight: FontWeight.w700),
    ),
    child: Text(label),
  );
}

/// Yazı boyutu büyütülmüş mü? Büyükse kart düğmeleri yazının altına iner (F10).
bool largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) > 20;

const _months = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
];

/// "Bugün, 2 Ocak", "Dün, 1 Ocak", "28 Aralık"
String dayLabel(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(DateTime(d.year, d.month, d.day)).inDays;
  final text = '${d.day} ${_months[d.month - 1]}';
  if (diff == 0) return 'Bugün, $text';
  if (diff == 1) return 'Dün, $text';
  return text;
}

/// Biten ürünün alt yazısı: "Bugün bitti", "Dün bitti", "5 gün önce bitti".
String finishedLabel(String? isoDate) {
  final d = isoDate == null ? null : DateTime.tryParse(isoDate);
  if (d == null) return 'Bitti';
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (days <= 0) return 'Bugün bitti';
  if (days == 1) return 'Dün bitti';
  return '$days gün önce bitti';
}