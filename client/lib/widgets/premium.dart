import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme.dart';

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
    if (!blur) return content;
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: content,
      ),
    );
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
  });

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
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                  child: IconTheme.merge(
                    data: const IconThemeData(color: Colors.white, size: 20),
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

/// Deep background with soft, slowly drifting radial glow blobs.
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key, this.mood = AmbientMood.idle, required this.child});

  final AmbientMood mood;
  final Widget child;

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

enum AmbientMood { idle, working, connected }

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final primary = switch (widget.mood) {
      AmbientMood.connected => p.success,
      AmbientMood.working => p.glowSecondary,
      AmbientMood.idle => p.glowPrimary,
    };
    final secondary = switch (widget.mood) {
      AmbientMood.connected => Vpn13Tokens.successTeal,
      AmbientMood.working => p.glowPrimary,
      AmbientMood.idle => p.glowSecondary,
    };
    final strength = p.isDark ? .30 : .45;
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
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _drift,
              builder: (context, _) {
                final t = Curves.easeInOut.transform(_drift.value);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    _Blob(
                      alignment: Alignment(-1.1 + t * .5, -1.05 + t * .15),
                      size: 420,
                      color: primary.withValues(alpha: strength),
                    ),
                    _Blob(
                      alignment: Alignment(1.15 - t * .4, -.15 + t * .25),
                      size: 360,
                      color: secondary.withValues(alpha: strength * .75),
                    ),
                    _Blob(
                      alignment: Alignment(-.6 + t * .3, 1.2 - t * .1),
                      size: 380,
                      color: Vpn13Tokens.accentViolet.withValues(alpha: strength * .45),
                    ),
                  ],
                );
              },
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.alignment, required this.size, required this.color});

  final Alignment alignment;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Align(
        alignment: alignment,
        child: IgnorePointer(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [color, color.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
      );
}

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
          Container(
            width: 4,
            height: 14,
            decoration: BoxDecoration(
              gradient: Vpn13Tokens.accentGradient,
              borderRadius: BorderRadius.circular(4),
            ),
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
      decoration: BoxDecoration(
        color: gradient == null ? tint.withValues(alpha: .14) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(size * .32),
        border: Border.all(color: tint.withValues(alpha: .22)),
      ),
      child: Icon(icon, color: gradient == null ? tint : Colors.white, size: size * .5),
    );
  }
}
