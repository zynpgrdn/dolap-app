import 'package:flutter/material.dart';

import '../theme.dart';
import 'floating.dart';
import 'food_art.dart';
import 'pattern_header.dart';

/// Hesap adımlarının ortak üst bölümü (U13): e-posta doğrulama, şifremi unuttum, tercihler.
/// Kayıt ekranındaki gibi: solda geri düğmesi ve başlık, sağda sallanan çizim.
class AccountHeader extends StatelessWidget {
  final HeaderTone tone;
  final String title;
  final String? subtitle;
  final String art; // assets/cizimler/food/<art>.svg
  final VoidCallback? onBack; // null ise geri düğmesi yok
  final Widget? action; // sağ üstte, ör. "Çıkış yap"

  const AccountHeader({
    super.key,
    required this.tone,
    required this.title,
    required this.art,
    this.subtitle,
    this.onBack,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    // Büyük yazıda çizim yazının üstüne binmesin
    final large = MediaQuery.textScalerOf(context).scale(16) > 20;
    final artSize = large ? 72.0 : 100.0;
    final ink = tone.foreground;
    return PatternHeader(
      tone: tone,
      sparkles: true,
      padding: EdgeInsets.fromLTRB(24, onBack == null && action == null ? 24 : 8, 16, 26),
      decorations: [
        Positioned(right: 16, bottom: 14, child: Floating(child: FoodArt(art, size: artSize))),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onBack != null || action != null)
            Row(
              children: [
                if (onBack != null)
                  Transform.translate(
                    offset: const Offset(-12, 0),
                    child: IconButton(
                      tooltip: 'Geri',
                      color: ink,
                      icon: const Icon(Icons.arrow_back_ios_new_rounded),
                      onPressed: onBack,
                    ),
                  ),
                const Spacer(),
                if (action != null) action!,
              ],
            ),
          Padding(
            padding: EdgeInsets.only(right: artSize + 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(title,
                      style: TextStyle(
                          fontSize: 28, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: ink)),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text(subtitle!, style: TextStyle(fontSize: 15, height: 1.4, color: ink)),
                ],
              ],
            ),
          ),
          SizedBox(height: large ? 0 : 20),
        ],
      ),
    );
  }
}

/// Üst bölümün sağındaki küçük beyaz düğme: "Çıkış yap".
class HeaderPillButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  const HeaderPillButton({super.key, required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      backgroundColor: Colors.white.withValues(alpha: 0.9),
      foregroundColor: AppColors.ink,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(fontFamily: AppTheme.fontFamily, fontSize: 14, fontWeight: FontWeight.w700),
    ),
    child: Text(label),
  );
}