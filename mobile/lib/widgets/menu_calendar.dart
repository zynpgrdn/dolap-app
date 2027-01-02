import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'food_art.dart';
import 'sparkle.dart';

const _months = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
const _weekdays = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
const _weekdaysShort = ['Pzt', 'Salı', 'Çar', 'Per', 'Cuma', 'Cmt', 'Paz'];

/// Ana sayfadaki "Günün menüsü" duvar takvimi (U17).
/// Her yaprakta bir günün üç yemeği var; "Yaprağı kopar"a basınca yaprak kopup düşer ve
/// ertesi günün menüsü görünür. Son yapraktan sonra bugüne döner.
/// [days]: GET /menu'nün days listesi: [{date, weekday, dishes: [{id, title, course, missing}]}].
class MenuCalendar extends StatefulWidget {
  final List<Map<String, dynamic>> days;
  final void Function(Map<String, dynamic> dish) onOpenDish;
  const MenuCalendar({super.key, required this.days, required this.onOpenDish});

  /// Takvimin kapladığı yükseklik.
  static const height = 404.0;

  @override
  State<MenuCalendar> createState() => _MenuCalendarState();
}

class _MenuCalendarState extends State<MenuCalendar> with SingleTickerProviderStateMixin {
  late final AnimationController _tear = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        setState(() => _index = _next(_index));
        _tear.value = 0;
      }
    });
  int _index = 0;

  int _next(int i) => widget.days.isEmpty ? 0 : (i + 1) % widget.days.length;

  @override
  void didUpdateWidget(MenuCalendar old) {
    super.didUpdateWidget(old);
    if (_index >= widget.days.length) _index = 0;
  }

  @override
  void dispose() {
    _tear.dispose();
    super.dispose();
  }

  void _tearOff() {
    if (_tear.isAnimating || widget.days.length < 2) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _index = _next(_index)); // animasyonlar kapalıysa doğrudan geç
      return;
    }
    _tear.forward(from: 0);
  }

  Widget _leaf(int i, {required bool front}) => _Leaf(
        day: widget.days[i],
        index: i,
        nextDay: widget.days[_next(i)],
        nextIsToday: _next(i) == 0,
        onTear: front ? _tearOff : null,
        onOpenDish: widget.onOpenDish,
      );

  @override
  Widget build(BuildContext context) {
    if (widget.days.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: MenuCalendar.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Arkadaki kâğıt kenarları
          Positioned(
            left: 8, right: 8, top: 40, bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFD9CDAF),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
              ),
            ),
          ),
          Positioned(
            left: 4, right: 4, top: 40, bottom: 5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFEFE5CB),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
              ),
            ),
          ),
          // Alttaki yaprak (ertesi gün) ve öndeki yaprak
          Positioned(left: 0, right: 0, top: 24, bottom: 10, child: _leaf(_next(_index), front: false)),
          Positioned(
            left: 0, right: 0, top: 24, bottom: 10,
            child: AnimatedBuilder(
              animation: _tear,
              builder: (context, child) {
                final t = _tear.value;
                if (t == 0) return child!;
                double angle, dx = 0, dy;
                if (t < 0.3) {
                  final p = t / 0.3;
                  angle = 9 * p;
                  dy = 6 * p;
                } else {
                  final p = Curves.easeIn.transform((t - 0.3) / 0.7);
                  angle = 9 + 25 * p;
                  dx = 150 * p;
                  dy = 6 + 700 * p;
                }
                return Opacity(
                  opacity: t > 0.9 ? (1 - t) / 0.1 : 1,
                  child: Transform.translate(
                    offset: Offset(dx, dy),
                    child: Transform.rotate(angle: angle * math.pi / 180, alignment: Alignment.topLeft, child: child),
                  ),
                );
              },
              child: _leaf(_index, front: true),
            ),
          ),
          // Kırmızı tutturma çubuğu ve halkalar
          Positioned(
            left: -4, right: -4, top: 0, height: 32,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 26),
              decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(12)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: List.generate(
                  6,
                  (_) => Container(
                    width: 9,
                    height: 24,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceWarm,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Koparırken saçılan pırıltılar
          AnimatedBuilder(
            animation: _tear,
            builder: (context, _) => _tear.value == 0
                ? const SizedBox.shrink()
                : Positioned.fill(child: IgnorePointer(child: _Confetti(t: _tear.value))),
          ),
        ],
      ),
    );
  }
}

class _Confetti extends StatelessWidget {
  final double t;
  const _Confetti({required this.t});

  static const _colors = [
    AppColors.secondary, Colors.white, AppColors.amber, Color(0xFFF06C93), AppColors.secondary,
    Colors.white, Color(0xFF7DBB4C), AppColors.amber, Colors.white, AppColors.secondary,
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      return Stack(clipBehavior: Clip.none, children: [
        for (var k = 0; k < _colors.length; k++)
          () {
            final delay = k * 0.04;
            final p = ((t - delay) / 0.86).clamp(0.0, 1.0);
            final x = ((k * 37) % 70 - 30).toDouble();
            final y = (k % 3 != 0 ? 60 + (k * 23) % 90 : -46).toDouble();
            final size = 12.0 + (k * 5) % 11;
            return Positioned(
              left: c.maxWidth * (92 - k * 9) / 100 + x * p,
              top: 34 + y * p,
              child: Opacity(
                opacity: 1 - p,
                child: Transform.rotate(
                  angle: p * 260 * math.pi / 180,
                  child: _colors[k] == Colors.white
                      ? Container(
                          width: size * 0.7,
                          height: size * 0.5,
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2)),
                        )
                      : Sparkle(size: size, color: _colors[k]),
                ),
              ),
            );
          }(),
      ]);
    });
  }
}

class _Leaf extends StatelessWidget {
  final Map<String, dynamic> day;
  final int index;
  final Map<String, dynamic> nextDay;
  final bool nextIsToday;
  final VoidCallback? onTear; // null: arkadaki yaprak
  final void Function(Map<String, dynamic> dish) onOpenDish;
  const _Leaf({
    required this.day,
    required this.index,
    required this.nextDay,
    required this.nextIsToday,
    required this.onTear,
    required this.onOpenDish,
  });

  static String _weekdayOf(Map<String, dynamic> d) {
    final w = (d['weekday'] as int?) ?? DateTime.parse(d['date'] as String).weekday;
    return _weekdays[(w - 1) % 7];
  }

  @override
  Widget build(BuildContext context) {
    final date = DateTime.parse(day['date'] as String);
    final w = (day['weekday'] as int?) ?? date.weekday;
    final tag = switch (index) { 0 => 'Bugün', 1 => 'Yarın', _ => _weekdaysShort[(w - 1) % 7] };
    final dishes = (day['dishes'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(18)),
        boxShadow: [BoxShadow(color: Color(0x2E3C2800), blurRadius: 5, offset: Offset(0, 3))],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 24, 10, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 50),
                  child: Text(
                    '${date.day}',
                    style: const TextStyle(
                      fontSize: 76, height: 70 / 76, fontWeight: FontWeight.w800, letterSpacing: -4, color: AppColors.danger),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${_months[date.month - 1]} ${date.year}',
                          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.ink)),
                      Text(_weekdays[(w - 1) % 7], style: const TextStyle(fontSize: 15, color: AppColors.inkSoft)),
                    ],
                  ),
                ),
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                  decoration: BoxDecoration(
                    color: index == 0 ? AppColors.secondary : const Color(0xFFF1EAD8),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(tag, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(0, 12, 8, 8),
              child: CustomPaint(size: Size(double.infinity, 2), painter: _DashPainter()),
            ),
            Expanded(
              child: ClipRect(
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: dishes.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.only(top: 24),
                          child: Text('Bu gün için uygun yemek bulunamadı.',
                              style: TextStyle(fontSize: 15, color: AppColors.inkSoft)),
                        )
                      : Column(children: [for (final d in dishes) _DishRow(dish: d, onTap: () => onOpenDish(d))]),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Sırada: ${nextIsToday ? 'Bugün' : _weekdayOf(nextDay)}',
                    style: const TextStyle(fontSize: 13, color: AppColors.inkSoft),
                  ),
                ),
                TextButton(
                  onPressed: onTear,
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  child: const Text('Yaprağı kopar', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DishRow extends StatelessWidget {
  final Map<String, dynamic> dish;
  final VoidCallback onTap;
  const _DishRow({required this.dish, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final missing = (dish['missing'] as List? ?? []).map((m) => m is Map ? '${m['name']}' : '$m').toList();
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 62,
        child: Row(
          children: [
            CourseArt(dish['course'] as String?, size: 54),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (dish['title'] ?? '').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, height: 21 / 17, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                  Text(
                    missing.isEmpty ? 'Hepsi dolabında' : 'Eksik: ${missing.join(', ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 17 / 13,
                      fontWeight: FontWeight.w600,
                      color: missing.isEmpty ? AppColors.primaryDark : AppColors.warning,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Yaprağın üst kısmını yemeklerden ayıran kesik çizgi.
class _DashPainter extends CustomPainter {
  const _DashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.divider
      ..strokeWidth = 2;
    for (double x = 0; x < size.width; x += 10) {
      canvas.drawLine(Offset(x, 1), Offset(math.min(x + 5, size.width), 1), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}
