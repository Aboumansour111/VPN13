import 'package:flutter/material.dart';

import '../theme.dart';
import 'girih.dart';

/// Translucent "glass" surface with a hairline border.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = Vpn13Tokens.radiusLg,
    this.color,
    this.borderColor,
    this.gradient,
    this.onTap,
    this.blur = false,
    this.glow,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final Color? borderColor;
  final Gradient? gradient;
  final VoidCallback? onTap;
  final bool blur;
  final Color? glow;

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final shape = BorderRadius.circular(radius);
    Widget content = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: shape,
        child: Padding(padding: padding, child: child),
      ),
    );
    content = DecoratedBox(
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? p.surface) : null,
        gradient: gradient,
        borderRadius: shape,
        border: Border.all(color: borderColor ?? p.border),
        boxShadow: [
          if (glow != null)
            BoxShadow(color: glow!.withValues(alpha: .28), blurRadius: 28, spreadRadius: -4),
          if (!p.isDark && gradient == null && (color ?? p.surface).a > .95)
            BoxShadow(color: p.shadow, blurRadius: 22, offset: const Offset(0, 8), spreadRadius: -10),
        ],
      ),
      child: ClipRRect(borderRadius: shape, child: content),
    );
    // The «ترنج» design uses opaque tile surfaces; [blur] is kept for API
    // compatibility but no backdrop blur is stacked (cheaper on low-end GPUs).
    return content;
  }
}

/// Primary call-to-action with the brand gradient.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.gradient = Vpn13Tokens.accentGradient,
    this.height = 54,
    this.radius = Vpn13Tokens.radiusMd,
    this.foreground = Vpn13Tokens.onGold,
  });

  final Color foreground;
  final VoidCallback? onPressed;
  final Widget child;
  final Gradient gradient;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final shape = BorderRadius.circular(radius);
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: enabled ? 1 : .55,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: shape,
          boxShadow: [
            if (enabled)
              BoxShadow(
                color: gradient.colors.last.withValues(alpha: .35),
                blurRadius: 22,
                offset: const Offset(0, 8),
                spreadRadius: -6,
              ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onPressed,
            borderRadius: shape,
            child: SizedBox(
              height: height,
              child: Center(
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: foreground,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                  child: IconTheme.merge(
                    data: IconThemeData(color: foreground, size: 20),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Background: deep tile ground, a faint girih lattice and one soft pool of
/// light behind the medallion whose colour follows the connection mood.
class AmbientBackground extends StatelessWidget {
  const AmbientBackground({super.key, this.mood = AmbientMood.idle, required this.child, this.glowCenter = const Alignment(0, -.18)});

  final AmbientMood mood;
  final Widget child;
  final Alignment glowCenter;

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final glow = switch (mood) {
      AmbientMood.connected => p.success.withValues(alpha: p.isDark ? .20 : .22),
      AmbientMood.working => p.accent.withValues(alpha: p.isDark ? .16 : .20),
      AmbientMood.idle => p.glowPrimary.withValues(alpha: p.isDark ? .30 : .22),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.background, p.backgroundDeep],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: GirihLatticePainter(
                  color: p.accent.withValues(alpha: p.isDark ? .07 : .10),
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: glow),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (context, color, _) => DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: glowCenter,
                    radius: .85,
                    colors: [color ?? glow, (color ?? glow).withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

enum AmbientMood { idle, working, connected }

/// Small uppercase-style label above a group of settings or cards.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
      child: Row(
        children: [
          SizedBox(
            width: 12,
            height: 12,
            child: CustomPaint(painter: _StarBulletPainter(p.accent)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: p.inkMuted, fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Rounded icon badge with a soft tinted background.
class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    required this.icon,
    this.color,
    this.size = 42,
    this.gradient,
  });

  final IconData icon;
  final Color? color;
  final double size;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final tint = color ?? p.accent;
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: gradient == null ? tint.withValues(alpha: .14) : null,
        gradient: gradient,
        shape: OctagonBorder(side: BorderSide(color: tint.withValues(alpha: .32))),
      ),
      child: Icon(icon, color: gradient == null ? tint : Vpn13Tokens.onGold, size: size * .5),
    );
  }
}

class _StarBulletPainter extends CustomPainter {
  _StarBulletPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    canvas.drawPath(starPath(size.center(Offset.zero), r, r * .5), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_StarBulletPainter old) => old.color != color;
}
