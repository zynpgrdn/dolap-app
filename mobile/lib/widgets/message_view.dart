import 'package:flutter/material.dart';

/// Boş liste ve hata görünümü: ortada ikon, açıklama, isteğe bağlı "Tekrar dene" (U04).
class MessageView extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback? onRetry;
  const MessageView({super.key, required this.icon, required this.text, this.onRetry});

  /// Hata için kısayol.
  const MessageView.error({super.key, required this.text, required this.onRetry})
      : icon = Icons.cloud_off;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Colors.grey),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: onRetry, child: const Text('Tekrar dene')),
            ],
          ],
        ),
      ),
    );
  }
}
