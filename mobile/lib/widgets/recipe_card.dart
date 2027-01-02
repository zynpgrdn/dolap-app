import 'package:flutter/material.dart';

/// Bir tarif türünün kartta nasıl görüneceği (U04).
/// Renkler tasarım panosundaki Tarifler ekranından. U02'de AppColors'a taşınacak,
/// ikonlar da dolapp-cizimler.zip'teki çizimlerle değişecek.
class CourseStyle {
  final String label;
  final Color background;
  final Color ink;
  final IconData icon; // U02'ye kadar çizim yerine
  const CourseStyle(this.label, this.background, this.ink, this.icon);
}

/// Türlerin adları ve renkleri (backend courses.py → COURSES ile aynı anahtarlar).
const Map<String, CourseStyle> kCourses = {
  'main': CourseStyle('Ana yemek', Color(0xFFFFD9C7), Color(0xFF8A2F14), Icons.dinner_dining),
  'soup': CourseStyle('Çorba', Color(0xFFFFE3B0), Color(0xFF7A4300), Icons.soup_kitchen),
  'salad': CourseStyle('Salata', Color(0xFFE2F2C4), Color(0xFF4A5A10), Icons.eco),
  'side': CourseStyle('Pilav / Makarna', Color(0xFFCFE8F3), Color(0xFF14506B), Icons.rice_bowl),
  'meze': CourseStyle('Meze / Zeytinyağlı', Color(0xFFD5EBCB), Color(0xFF2B5A2A), Icons.tapas),
  'pastry': CourseStyle('Hamur işi', Color(0xFFF7E0C0), Color(0xFF6B431A), Icons.bakery_dining),
  'dessert': CourseStyle('Tatlı', Color(0xFFFFDCE6), Color(0xFF86254F), Icons.cake),
  'breakfast': CourseStyle('Kahvaltılık', Color(0xFFFFE9A8), Color(0xFF6E4B00), Icons.egg_alt),
  'drink': CourseStyle('İçecek', Color(0xFFFFF0B3), Color(0xFF5F4A00), Icons.local_drink),
  'basics': CourseStyle('Ev yapımı temel', Color(0xFFEDE7DA), Color(0xFF5A4F3A), Icons.kitchen),
};

/// Türü belli olmayan tarifler için.
const kUnknownCourse = CourseStyle('', Color(0xFFE8EDE6), Color(0xFF3F4A3D), Icons.restaurant);

/// Türün ekrandaki adı, bilinmiyorsa null.
String? courseLabel(String? course) => kCourses[course]?.label;

const _inStockColor = Color(0xFF1F5F24);
const _missingColor = Color(0xFFA34700);
const _heartColor = Color(0xFFC62828);

/// Tarifler, Ne pişirsem? ve Asistan'daki ortak tarif kartı (U04).
///
/// [missing]: null ise dolap bilgisi yok, satır gösterilmez (ör. Tarifler listesi, U19'a kadar).
/// Boş liste ise "Hepsi dolabında", doluysa "Eksik: ...".
/// [hint]: isteğe bağlı ek satır, ör. "Domates · yarın son gün".
class RecipeCard extends StatelessWidget {
  final String title;
  final String? course;
  final List<String>? missing;
  final String? hint;
  final Color? hintColor;
  final bool isFavorite;
  final VoidCallback? onFavorite;
  final VoidCallback onTap;

  const RecipeCard({
    super.key,
    required this.title,
    required this.onTap,
    this.course,
    this.missing,
    this.hint,
    this.hintColor,
    this.isFavorite = false,
    this.onFavorite,
  });

  /// Backend'in tarif özetinden: {title, course, missing?}. missing [{id, name}] ya da ["ad"] olabilir.
  factory RecipeCard.fromMap(
    Map<String, dynamic> recipe, {
    Key? key,
    required VoidCallback onTap,
    bool withStock = false,
    String? hint,
    Color? hintColor,
  }) {
    List<String>? missing;
    final raw = recipe['missing'];
    if (raw is List) {
      missing = raw.map((m) => m is Map ? '${m['name']}' : '$m').toList();
    } else if (withStock) {
      missing = const [];
    }
    return RecipeCard(
      key: key,
      title: (recipe['title'] as String?) ?? '',
      course: recipe['course'] as String?,
      missing: missing,
      hint: hint,
      hintColor: hintColor,
      onTap: onTap,
    );
  }

  void _favorite(BuildContext context) {
    if (onFavorite != null) {
      onFavorite!();
      return;
    }
    // U20 (favoriler backend'i) gelene kadar
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Favoriler yakında geliyor.')));
  }

  @override
  Widget build(BuildContext context) {
    final style = kCourses[course] ?? kUnknownCourse;
    final missing = this.missing;
    final String? stock = missing == null
        ? null
        : missing.isEmpty
            ? 'Hepsi dolabında'
            : 'Eksik: ${missing.join(', ')}';

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: style.background,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(style.icon, size: 36, color: style.ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w700),
                    ),
                    if (style.label.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(style.label, style: const TextStyle(fontSize: 13, color: Color(0xFF586156))),
                    ],
                    if (hint != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        hint!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: hintColor ?? const Color(0xFF586156),
                        ),
                      ),
                    ],
                    if (stock != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        stock,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: missing!.isEmpty ? _inStockColor : _missingColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: isFavorite ? 'Favorilerden çıkar' : 'Favorilere ekle',
                onPressed: () => _favorite(context),
                icon: Icon(isFavorite ? Icons.favorite : Icons.favorite_border, color: _heartColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
