import 'package:flutter/material.dart';

import 'food_art.dart';

/// Dolap ürününün resmi: çizimi varsa çizim (FoodArt.forProduct), yoksa kategorinin emojisi (U06 kuralı).
class ProductArt extends StatelessWidget {
  final String name;
  final String? category;
  final double size;
  const ProductArt({super.key, required this.name, this.category, this.size = 46});

  static const _categoryEmoji = {
    'meat': '\u{1F357}', 'chicken': '\u{1F357}', 'red-meat': '\u{1F969}', 'seafood': '\u{1F41F}',
    'dairy': '\u{1F95B}', 'cheese': '\u{1F9C0}', 'plant-milk': '\u{1F95B}', 'breakfast': '\u{1F373}',
    'vegetables': '\u{1F955}', 'greens': '\u{1F96C}', 'fruits': '\u{1F34E}', 'grains': '\u{1F33E}',
    'bakery': '\u{1F35E}', 'nuts': '\u{1F95C}', 'oils': '\u{1FAD2}', 'spices': '\u{1F336}\u{FE0F}',
    'sauces': '\u{1F96B}', 'baking': '\u{1F9C1}', 'drinks': '\u{1F964}',
  };

  @override
  Widget build(BuildContext context) {
    final art = FoodArt.forProduct(name);
    if (art != null) return FoodArt(art, size: size);
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: ExcludeSemantics(
          child: Text(_categoryEmoji[category] ?? '\u{1F9FA}', style: TextStyle(fontSize: size * 0.72)),
        ),
      ),
    );
  }
}
