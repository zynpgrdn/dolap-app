import 'package:flutter/material.dart';

import 'pantry_api.dart';

/// Miktar alanı + birim seçimi: [ 500 ] [ g ▾ ]
/// Ürün ekleme penceresinde ve "Miktarı düzenle"de kullanılır.
class QuantityInput extends StatelessWidget {
  final TextEditingController controller;
  final String unit;
  final ValueChanged<String> onUnitChanged;
  final String label;
  final String? errorText;

  const QuantityInput({
    super.key,
    required this.controller,
    required this.unit,
    required this.onUnitChanged,
    this.label = 'Miktar',
    this.errorText,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: label,
              errorText: errorText,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 110,
          child: DropdownButtonFormField<String>(
            initialValue: unit,
            decoration: const InputDecoration(
              labelText: 'Birim',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final entry in kUnits.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (value) {
              if (value != null) onUnitChanged(value);
            },
          ),
        ),
      ],
    );
  }
}
