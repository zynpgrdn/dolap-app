import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme.dart';
import 'sparkle.dart';

/// Ekranların üstündeki renkli, desenli, alt köşeleri yuvarlak bölüm (U02).
///
/// ```dart
/// PatternHeader(
///   tone: HeaderTone.yellow,
///   child: Text('Tarifler', style: Theme.of(context).textTheme.headlineMedium),
/// )
/// ```
/// İçindeki yazı ve simgeler tonun rengini (yeşilde beyaz, sarıda koyu) kendiliğinden alır.
class PatternHeader extends StatelessWidget {
  final HeaderTone tone;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// Durum çubuğunun altından başlasın mı? Ekranın en üstündeyse true kalsın.
  final bool safeTop;

  /// Sağ üstte ve solda üç pırıltı.
  final bool sparkles;

  /// Pırıltıdan başka süsler (ör. köşelere konan yiyecek çizimleri), Positioned ile.
  final List<Widget> decorations;

  const PatternHeader({
    super.key,
    required this.child,
    this.tone = HeaderTone.green,
    this.padding = const EdgeInsets.fromLTRB(20, 26, 20, 28),
    this.radius = 32,
    this.safeTop = true,
    this.sparkles = false,
    this.decorations = const [],
  });

  @override
  Widget build(BuildContext context) {
    final top = safeTop ? MediaQuery.paddingOf(context).top : 0.0;
    final fg = tone.foreground;
    final textTheme = Theme.of(context).textTheme.apply(bodyColor: fg, displayColor: fg);

    return ClipRRect(
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(radius)),
      child: ColoredBox(
        color: tone.background,
        child: Stack(
          children: [
            Positioned.fill(child: _PatternTiles(tone.patternAsset)),
            if (sparkles) ...[
              Positioned(right: 110, top: top + 26, child: const Sparkle(size: 22)),
              Positioned(
                right: 88,
                top: top + 54,
                child: const Sparkle(size: 13, color: Colors.white, delay: Duration(milliseconds: 800)),
              ),
              Positioned(
                left: 6,
                top: top + 96,
                child: const Sparkle(size: 15, delay: Duration(milliseconds: 1300)),
              ),
            ],
            ...decorations,
            Padding(
              padding: padding.add(EdgeInsets.only(top: top)),
              child: Theme(
                data: Theme.of(context).copyWith(textTheme: textTheme),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: fg),
                  child: IconTheme.merge(data: IconThemeData(color: fg), child: child),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 176x176'lık desen kutusunu bölümün tamamına döşer.
class _PatternTiles extends StatelessWidget {
  static const _tile = 176.0;
  final String asset;
  const _PatternTiles(this.asset);

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: LayoutBuilder(builder: (context, c) {
        final cols = (c.maxWidth / _tile).ceil();
        final rows = (c.maxHeight / _tile).ceil();
        return ClipRect(
          child: Stack(children: [
            for (var r = 0; r < rows; r++)
              for (var k = 0; k < cols; k++)
                Positioned(
                  left: k * _tile,
                  top: r * _tile,
                  child: SvgPicture.asset(asset, width: _tile, height: _tile),
                ),
          ]),
        );
      }),
    );
  }
}
