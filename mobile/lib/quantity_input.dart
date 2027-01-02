import 'package:flutter/material.dart';

import 'pantry_api.dart';
import 'theme.dart';

/// Miktar alanı + birim seçimi: [ 500 ] [ g ▾ ]
/// "Miktarı düzenle" ve "Yeniden aldım" pencerelerinde kullanılır.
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        QuantityStepper(controller: controller, unit: unit, errorText: errorText),
        const SizedBox(height: 10),
        UnitPicker(unit: unit, onChanged: onUnitChanged),
      ],
    );
  }
}

/// Çizimdeki miktar kutusu: [ − ]  1  [ + ]. Ortadaki sayıya dokunup elle de yazılır (0,5 gibi).
class QuantityStepper extends StatelessWidget {
  final TextEditingController controller;
  final String unit;
  final String? errorText;
  final VoidCallback? onChanged;
  const QuantityStepper({super.key, required this.controller, required this.unit, this.errorText, this.onChanged});

  /// Artır / azalt adımı: adet ve pakette 1, gram ve ml'de 100, kg ve L'de 0,5.
  double get _step => switch (unit) { 'g' || 'ml' => 100.0, 'kg' || 'l' => 0.5, _ => 1.0 };

  void _change(int direction) {
    final now = parseAmount(controller.text) ?? 0;
    var next = now + direction * _step;
    if (next <= 0) next = _step;
    final max = kMaxAmount[unit];
    if (max != null && next > max) next = max;
    controller.text = formatAmount(next);
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tip, int dir) => IconButton(
      tooltip: tip,
      onPressed: () => _change(dir),
      style: IconButton.styleFrom(
        backgroundColor: AppColors.successSoft,
        foregroundColor: AppColors.primaryDark,
        fixedSize: const Size(52, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      icon: Icon(icon, size: 26),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: errorText == null ? null : Border.all(color: AppColors.danger, width: 1.5),
          ),
          child: Row(
            children: [
              button(Icons.remove, 'Azalt', -1),
              Expanded(
                child: TextField(
                  controller: controller,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
                  onChanged: (_) => onChanged?.call(),
                  decoration: InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    suffixText: kUnits[unit] ?? unit,
                    suffixStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.inkSoft),
                  ),
                ),
              ),
              button(Icons.add, 'Artır', 1),
            ],
          ),
        ),
        if (errorText != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(errorText!,
                style: const TextStyle(color: AppColors.danger, fontSize: 13, fontWeight: FontWeight.w600)),
          ),
      ],
    );
  }
}

/// Birim seçimi: yan yana düğmeler, seçili olan koyu yeşil.
class UnitPicker extends StatelessWidget {
  final String unit;
  final ValueChanged<String> onChanged;
  const UnitPicker({super.key, required this.unit, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final e in kUnits.entries)
          Semantics(
            selected: e.key == unit,
            button: true,
            child: TextButton(
              onPressed: () => onChanged(e.key),
              style: TextButton.styleFrom(
                minimumSize: const Size(72, 46),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                backgroundColor: e.key == unit ? AppColors.primaryDark : AppColors.surface,
                foregroundColor: e.key == unit ? Colors.white : AppColors.ink,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(e.value),
            ),
          ),
      ],
    );
  }
}