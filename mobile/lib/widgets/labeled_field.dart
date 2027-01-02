import 'package:flutter/material.dart';

import '../theme.dart';

/// Çizimdeki form alanı: kalın etiket üstte, kutu altta, isteğe bağlı açıklama en altta.
///
/// ```dart
/// LabeledField(
///   label: 'E-posta',
///   helper: 'Buraya bir doğrulama kodu göndereceğiz.',
///   child: TextFormField(...),
/// )
/// ```
class LabeledField extends StatelessWidget {
  final String label;
  final Widget child;
  final String? helper;
  const LabeledField({super.key, required this.label, required this.child, this.helper});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        child,
        if (helper != null) ...[
          const SizedBox(height: 6),
          Text(helper!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.inkSoft)),
        ],
      ],
    );
  }
}

/// Şifre alanının sağındaki göz düğmesi.
class PasswordEye extends StatelessWidget {
  final bool hidden;
  final VoidCallback onPressed;
  const PasswordEye({super.key, required this.hidden, required this.onPressed});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: hidden ? 'Şifreyi göster' : 'Şifreyi gizle',
    color: AppColors.inkSoft,
    icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
    onPressed: onPressed,
  );
}

/// Yüklenirken dönen işaret gösteren ana düğme.
class LoadingButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback onPressed;
  const LoadingButton({super.key, required this.label, required this.loading, required this.onPressed});

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: loading ? null : onPressed,
    child: loading
        ? const SizedBox(
        height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
        : Text(label),
  );
}

/// Sunucudan gelen hata (ör. "Şifre yanlış"): formun içinde, düğmenin üstünde kırmızı kutuda
/// kalır. Alttan çıkıp kaybolan bildirim gibi gözden kaçmaz (F08).
class FormError extends StatelessWidget {
  final String text;
  const FormError(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, color: AppColors.dangerDark, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    fontSize: 14, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.dangerDark)),
          ),
        ],
      ),
    ),
  );
}