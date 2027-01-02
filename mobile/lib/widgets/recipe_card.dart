import 'package:flutter/material.dart';

import '../theme.dart';
import 'food_art.dart';

/// Türün ekrandaki adı ("Çorba"), bilinmiyorsa null. Renk ve çizim theme.dart → CourseStyle'da (U02).
String? courseLabel(String? course) => CourseStyle.byId[course]?.label;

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
    final label = courseLabel(course);
    final missing = this.missing;
    final String? stock = missing == null
        ? null
        : missing.isEmpty
            ? 'Hepsi dolabında'
            : 'Eksik: ${missing.join(', ')}';

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              CourseArt(course, size: 68),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 16, height: 1.25, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                    if (label != null) ...[
                      const SizedBox(height: 3),
                      Text(label, style: const TextStyle(fontSize: 13, color: AppColors.inkSoft)),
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
                          color: hintColor ?? AppColors.inkSoft,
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
                          color: missing!.isEmpty ? AppColors.primaryDark : AppColors.warning,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: isFavorite ? 'Favorilerden çıkar' : 'Favorilere ekle',
                onPressed: () => _favorite(context),
                icon: Icon(isFavorite ? Icons.favorite : Icons.favorite_border, color: AppColors.heart),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
