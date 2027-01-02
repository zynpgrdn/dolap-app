import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme.dart';

/// Alt menü (U02): beyaz, 5 sekme, seçili olan koyu yeşil ve simgesinin içi açık yeşil.
class AppNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  const AppNavBar({super.key, required this.selectedIndex, required this.onSelected});

  // Çizimdeki simgeler (24x24, çizgi kalınlığı 2)
  static const _items = [
    ('Ana Sayfa', 'M4 11l8-7 8 7v9h-5v-6H9v6H4z'),
    ('Dolabım', 'M6 3h12v18H6zM6 10h12M9 6v1M9 13v3'),
    ('Tarifler', 'M4 11h16a8 8 0 0 1-16 0zM9 4v3M14 4v3M7 20h10'),
    ('Asistan', 'M4 5h16v11H10l-4 4v-4H4z'),
    ('Profil', 'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 20c1-4 4-5.5 8-5.5s7 1.5 8 5.5'),
  ];

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      elevation: 8,
      shadowColor: const Color(0x33000000),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 76,
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(child: _item(i, _items[i].$1, _items[i].$2)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(int i, String label, String path) {
    final on = i == selectedIndex;
    final color = on ? AppColors.primaryDark : AppColors.inkSoft;
    final fill = on ? _hex(AppColors.primarySoft) : 'none';
    final svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="$fill" '
        'stroke="${_hex(color)}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
        '<path d="$path"/></svg>';
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: () => onSelected(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SvgPicture.string(svg, width: 24, height: 24),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12,
                fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
