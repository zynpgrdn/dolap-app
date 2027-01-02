import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Üst bölümlerdeki dört köşeli pırıltı (U02).
/// 2,4 saniyede bir küçülüp döner ve solar, sonra geri gelir.
/// Telefonda "animasyonları kapat" açıksa durur.
class Sparkle extends StatefulWidget {
  final double size;
  final Color color;

  /// Aynı anda yanıp sönmesinler diye her pırıltıya farklı gecikme verin (ör. 0, 0.8, 1.3 sn).
  final Duration delay;

  const Sparkle({
    super.key,
    this.size = 18,
    this.color = AppColors.secondary,
    this.delay = Duration.zero,
  });

  @override
  State<Sparkle> createState() => _SparkleState();
}

class _SparkleState extends State<Sparkle> with SingleTickerProviderStateMixin {
  static const _period = Duration(milliseconds: 2400);
  late final AnimationController _c = AnimationController(vsync: this, duration: _period);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offset = widget.delay.inMilliseconds / _period.inMilliseconds;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = (_c.value + offset) % 1.0;
          // 0 → 0,5: küçül, dön, sol. 0,5 → 1: geri gel.
          final e = Curves.easeInOut.transform(t < 0.5 ? t * 2 : (1 - t) * 2);
          return Opacity(
            opacity: 1 - 0.65 * e,
            child: Transform.rotate(
              angle: e * math.pi / 4,
              child: Transform.scale(
                scale: 1 - 0.55 * e,
                child: CustomPaint(
                  size: Size.square(widget.size),
                  painter: _SparklePainter(widget.color),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SparklePainter extends CustomPainter {
  final Color color;
  _SparklePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    // Çizimdeki yol, 24x24 kutuda: M12 1 c1.2 7 3.8 9.8 11 11 ...
    final s = size.width / 24;
    final p = Path()
      ..moveTo(12 * s, 1 * s)
      ..cubicTo(13.2 * s, 8 * s, 15.8 * s, 10.8 * s, 23 * s, 12 * s)
      ..cubicTo(15.8 * s, 13.2 * s, 13.2 * s, 16 * s, 12 * s, 23 * s)
      ..cubicTo(10.8 * s, 16 * s, 8.2 * s, 13.2 * s, 1 * s, 12 * s)
      ..cubicTo(8.2 * s, 10.8 * s, 10.8 * s, 8 * s, 12 * s, 1 * s)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparklePainter old) => old.color != color;
}
