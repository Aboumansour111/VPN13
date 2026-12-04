import 'package:flutter/material.dart';

import '../theme.dart';

/// VPN13 brand mark: a woven «شمسه» (two interlaced squares forming an
/// eight-point star) around a Persian-arch portal with a keyhole.
///
/// Rendered from the vector master (see /assets/icon); the light-theme asset
/// uses a deeper gold so the strapwork keeps contrast on parchment.
class Vpn13Mark extends StatelessWidget {
  const Vpn13Mark({super.key, required this.size, this.semanticLabel = 'VPN13'});

  final double size;
  final String? semanticLabel;

  static const darkAsset = 'assets/icon/vpn13_mark.png';
  static const lightAsset = 'assets/icon/vpn13_mark_light.png';

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    return Image.asset(
      p.isDark ? darkAsset : lightAsset,
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      semanticLabel: semanticLabel,
    );
  }
}

/// «VPN13» wordmark: heavy Latin caps with the numerals set in the accent gold.
class Vpn13Wordmark extends StatelessWidget {
  const Vpn13Wordmark({super.key, this.fontSize = 20, this.letterSpacing = .6});

  final double fontSize;
  final double letterSpacing;

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final base = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w900,
      height: 1.1,
      letterSpacing: letterSpacing,
      color: p.ink,
    );
    return Text.rich(
      TextSpan(children: [
        const TextSpan(text: 'VPN'),
        TextSpan(text: '13', style: TextStyle(color: p.accent)),
      ]),
      style: base,
      textDirection: TextDirection.ltr,
      semanticsLabel: 'VPN13',
    );
  }
}
