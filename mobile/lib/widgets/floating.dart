import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Hafifçe yukarı kalkıp eğilen ve geri inen süs (çizimdeki "salla" hareketi).
/// Giriş ve kayıt ekranlarındaki yiyecek çizimlerinde kullanılır.
/// Telefonda "animasyonları kapat" açıksa durur.
class Floating extends StatefulWidget {
  final Widget child;
  final Duration period;
  final Duration delay;
  const Floating({
    super.key,
    required this.child,
    this.period = const Duration(milliseconds: 4500),
    this.delay = Duration.zero,
  });

  @override
  State<Floating> createState() => _FloatingState();
}

class _FloatingState extends State<Floating> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.period);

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
    final offset = widget.delay.inMilliseconds / widget.period.inMilliseconds;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = (_c.value + offset) % 1.0;
        final e = Curves.easeInOut.transform(t < 0.5 ? t * 2 : (1 - t) * 2);
        return Transform.translate(
          offset: Offset(0, -6 * e),
          child: Transform.rotate(angle: e * 3 * math.pi / 180, child: child),
        );
      },
    );
  }
}
