import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme.dart';

/// assets/cizimler/food içindeki bir çizim (U02).
/// Adlar: all, breakfast, dessert, drink, main, meze, pastry, salad, side, soup,
/// apple, carrot, cheese, egg, milk, mushroom, spinach, tomato, chef, fridge, mail.
class FoodArt extends StatelessWidget {
  final String name;
  final double size;
  const FoodArt(this.name, {super.key, this.size = 48});

  /// Giriş ekranındaki buzdolabı.
  const FoodArt.fridge({super.key, this.size = 196}) : name = 'fridge';

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'assets/cizimler/food/$name.svg',
        width: size,
        height: size,
        excludeFromSemantics: true,
      );

  /// Ürünün çizimi varsa adı, yoksa null (o zaman emoji kalır, U06).
  /// Örnek: "Domates" -> "tomato", "Kaşar peyniri" -> "cheese".
  static String? forProduct(String productName) {
    final n = productName.toLowerCase().replaceAll('I', 'ı').replaceAll('İ', 'i');
    const words = {
      'domates': 'tomato',
      'süt': 'milk',
      'yumurta': 'egg',
      'peynir': 'cheese',
      'ıspanak': 'spinach',
      'havuç': 'carrot',
      'elma': 'apple',
      'mantar': 'mushroom',
    };
    for (final e in words.entries) {
      if (n.contains(e.key)) return e.value;
    }
    return null;
  }
}

/// Tarif türünün renkli kutu içindeki çizimi (tarif kartı, ana sayfa, menü).
/// Tür bilinmiyorsa "Hepsi" çizimi gösterilir.
class CourseArt extends StatelessWidget {
  final String? courseId;
  final double size;
  const CourseArt(this.courseId, {super.key, this.size = 54});

  @override
  Widget build(BuildContext context) {
    final style = CourseStyle.of(courseId);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      child: FoodArt(style.art, size: size * 0.8),
    );
  }
}
