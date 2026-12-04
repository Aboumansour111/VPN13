import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
// «ترنج و لچک» — geometry kit.
//
// The whole UI is composed like a Persian carpet or a tiled book cover:
// a central medallion (ترنج / شمسه) that is the connect control, quarter
// medallions in the corners (لچک) that hold brand, flag and navigation, an
// inscription band (کتیبه) for the salavat, and mihrab-arched chambers for
// the secondary screens. Everything here is plain CustomPainter / ShapeBorder
// work, so it stays cheap to paint and needs no extra packages.
// ─────────────────────────────────────────────────────────────────────────────

/// Path of an n-pointed star (alternating outer / inner vertices).
Path starPath(Offset c, double outer, double inner, {int points = 8, double rotation = -math.pi / 2}) {
  final path = Path();
  final step = math.pi / points;
  for (var i = 0; i < points * 2; i++) {
    final r = i.isEven ? outer : inner;
    final a = rotation + i * step;
    final p = c + Offset(math.cos(a) * r, math.sin(a) * r);
    if (i == 0) {
      path.moveTo(p.dx, p.dy);
    } else {
      path.lineTo(p.dx, p.dy);
    }
  }
  return path..close();
}

/// Regular polygon path.
Path polygonPath(Offset c, double r, int sides, {double rotation = 0}) {
  final path = Path();
  for (var i = 0; i < sides; i++) {
    final a = rotation + i * 2 * math.pi / sides;
    final p = c + Offset(math.cos(a) * r, math.sin(a) * r);
    if (i == 0) {
      path.moveTo(p.dx, p.dy);
    } else {
      path.lineTo(p.dx, p.dy);
    }
  }
  return path..close();
}

// ── Background lattice ───────────────────────────────────────────────────────

/// A faint girih lattice: 8-point stars on a square grid joined tip to tip,
/// with small rotated squares in each cell. Painted once (static).
class GirihLatticePainter extends CustomPainter {
  GirihLatticePainter({required this.color, this.cell = 64});

  final Color color;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9;
    final outer = cell * .36;
    final inner = outer * .62;
    final cols = (size.width / cell).ceil() + 1;
    final rows = (size.height / cell).ceil() + 1;
    final ox = (size.width - (cols - 1) * cell) / 2;
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        final c = Offset(ox + i * cell, j * cell);
        canvas.drawPath(starPath(c, outer, inner, rotation: -math.pi / 2), stroke);
        // Tip-to-tip ties to the right and below.
        canvas.drawLine(c + Offset(outer, 0), c + Offset(cell - outer, 0), stroke);
        canvas.drawLine(c + Offset(0, outer), c + Offset(0, cell - outer), stroke);
        // Small square ("lozenge") in the middle of each cell.
        canvas.drawPath(
          polygonPath(c + Offset(cell / 2, cell / 2), cell * .17, 4, rotation: math.pi / 4),
          stroke,
        );
      }
    }
  }

  @override
  bool shouldRepaint(GirihLatticePainter old) => old.color != color || old.cell != cell;
}

// ── The medallion (شمسه) ─────────────────────────────────────────────────────

/// Eight kite-shaped tiles that form a «شمسه» star.
///
/// [assembly] 0 → tiles drift apart and twist; 1 → tiles locked into a star.
/// [fill] 0 → outlined; 1 → glazed with [fillColors].
/// [spin] rotates the outer halo (0..1 = one turn).
/// [trace] 0..1 draws the "tunnel forming" arc around the medallion.
class ShamsehPainter extends CustomPainter {
  ShamsehPainter({
    required this.assembly,
    required this.fill,
    required this.spin,
    required this.trace,
    required this.lineColor,
    required this.fillColors,
    required this.haloColor,
    required this.ringColor,
    this.showTrace = false,
  });

  final double assembly;
  final double fill;
  final double spin;
  final double trace;
  final Color lineColor;
  final List<Color> fillColors;
  final Color haloColor;
  final Color ringColor;
  final bool showTrace;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final full = size.shortestSide / 2;
    final ringR = full * .96;
    final starR = full * .74;
    final kiteMid = starR * .58;
    final innerR = starR * .30;

    // Outer ring with 32 ticks — the "frame" of the medallion.
    final ring = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(c, ringR, ring);
    canvas.drawCircle(c, ringR - 7, ring..strokeWidth = .8);
    final tick = Paint()
      ..color = ringColor
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 32; i++) {
      final a = i * math.pi / 16 + spin * 2 * math.pi * .25;
      final long = i % 4 == 0;
      final r1 = ringR - 7;
      final r2 = ringR - (long ? 0 : 3.5);
      canvas.drawLine(
        c + Offset(math.cos(a) * r1, math.sin(a) * r1),
        c + Offset(math.cos(a) * r2, math.sin(a) * r2),
        tick,
      );
    }

    // Tunnel-forming trace: a bright arc that sweeps around the ring.
    if (showTrace) {
      final rect = Rect.fromCircle(center: c, radius: ringR - 3.5);
      final sweep = math.pi * .55;
      final start = -math.pi / 2 + trace * 2 * math.pi;
      final arc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: sweep,
          colors: [haloColor.withValues(alpha: 0), haloColor],
          transform: GradientRotation(start),
        ).createShader(rect);
      canvas.drawArc(rect, start, sweep, false, arc);
    }

    // Halo: a thin 16-point star that slowly turns behind the medallion.
    if (fill > 0) {
      final halo = Paint()
        ..color = haloColor.withValues(alpha: .38 * fill)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawPath(
        starPath(c, ringR - 11, starR * .9, points: 16, rotation: spin * 2 * math.pi),
        halo,
      );
    }

    // The eight kites.
    final a = assembly.clamp(0.0, 1.0);
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.6
      ..color = lineColor.withValues(alpha: .55 + .45 * a);
    if (fill > 0) {
      fillPaint.shader = RadialGradient(
        colors: fillColors.map((col) => col.withValues(alpha: col.a * fill)).toList(),
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: starR));
    }
    for (var i = 0; i < 8; i++) {
      final theta = -math.pi / 2 + i * math.pi / 4;
      final drift = (1 - a) * starR * .22;
      final twist = (1 - a) * (i.isEven ? .32 : -.32);
      final kite = Path()
        ..moveTo(math.cos(theta) * innerR, math.sin(theta) * innerR)
        ..lineTo(math.cos(theta - math.pi / 8) * kiteMid, math.sin(theta - math.pi / 8) * kiteMid)
        ..lineTo(math.cos(theta) * starR, math.sin(theta) * starR)
        ..lineTo(math.cos(theta + math.pi / 8) * kiteMid, math.sin(theta + math.pi / 8) * kiteMid)
        ..close();
      final centroidR = (innerR + starR + 2 * kiteMid * math.cos(math.pi / 8)) / 4;
      final centroid = Offset(math.cos(theta) * centroidR, math.sin(theta) * centroidR);
      canvas.save();
      canvas.translate(c.dx + math.cos(theta) * drift, c.dy + math.sin(theta) * drift);
      canvas.translate(centroid.dx, centroid.dy);
      canvas.rotate(twist);
      canvas.translate(-centroid.dx, -centroid.dy);
      if (fill > 0) {
        canvas.drawPath(kite, fillPaint);
      }
      canvas.drawPath(kite, line);
      canvas.restore();
    }

    // Inner octagon — the "well" the label sits in.
    final well = polygonPath(c, innerR * 1.02, 8, rotation: math.pi / 8);
    canvas.drawPath(
      well,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = lineColor.withValues(alpha: .4 + .6 * a),
    );
  }

  @override
  bool shouldRepaint(ShamsehPainter old) =>
      old.assembly != assembly ||
      old.fill != fill ||
      old.spin != spin ||
      old.trace != trace ||
      old.showTrace != showTrace ||
      old.lineColor != lineColor ||
      old.haloColor != haloColor ||
      old.ringColor != ringColor;
}

// ── Corner pieces (لچک) ─────────────────────────────────────────────────────

/// A quarter medallion anchored to a screen corner.
class LachakPainter extends CustomPainter {
  LachakPainter({
    required this.corner,
    required this.fill,
    required this.line,
    this.highlight = 0,
  });

  /// Which corner of the box the quarter disc is centred on.
  final Alignment corner;
  final Color fill;
  final Color line;
  final double highlight;

  @override
  void paint(Canvas canvas, Size size) {
    final c = corner.alongSize(size);
    final r = math.min(size.width, size.height);
    final start = switch (corner) {
      Alignment.bottomRight => math.pi,
      Alignment.bottomLeft => -math.pi / 2,
      Alignment.topLeft => 0.0,
      _ => math.pi / 2, // topRight
    };
    const sweep = math.pi / 2;

    final disc = Path()
      ..moveTo(c.dx, c.dy)
      ..arcTo(Rect.fromCircle(center: c, radius: r), start, sweep, false)
      ..close();
    canvas.drawPath(disc, Paint()..color = fill);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = line
      ..strokeWidth = 1.3;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r - 1), start, sweep, false, stroke);
    canvas.drawArc(Rect.fromCircle(center: c, radius: r - 6), start, sweep, false, stroke..strokeWidth = .8);

    // Scalloped inner border: small half-circles along an inner arc.
    final scR = r - 11;
    const count = 7;
    final scallop = Paint()
      ..style = PaintingStyle.stroke
      ..color = line.withValues(alpha: line.a * .8)
      ..strokeWidth = .9;
    for (var i = 0; i <= count; i++) {
      final a = start + sweep * i / count;
      final p = c + Offset(math.cos(a), math.sin(a)) * scR;
      canvas.drawCircle(p, 3.2, scallop);
    }

    // Half star at the corner itself.
    canvas.save();
    canvas.clipPath(disc);
    canvas.drawPath(
      starPath(c, r * .42, r * .26, rotation: start + math.pi / 8),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = line.withValues(alpha: line.a * (.55 + .45 * highlight))
        ..strokeWidth = 1,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(LachakPainter old) =>
      old.corner != corner || old.fill != fill || old.line != line || old.highlight != highlight;
}

/// Hit-test only inside the quarter disc.
class QuarterDiscClipper extends CustomClipper<Path> {
  const QuarterDiscClipper(this.corner);

  final Alignment corner;

  @override
  Path getClip(Size size) {
    final c = corner.alongSize(size);
    final r = math.min(size.width, size.height);
    return Path()..addOval(Rect.fromCircle(center: c, radius: r));
  }

  @override
  bool shouldReclip(QuarterDiscClipper old) => old.corner != corner;
}

// ── Inscription band (کتیبه) ────────────────────────────────────────────────

/// A cartouche with pointed ends and a double hairline frame.
class CartoucheBorder extends ShapeBorder {
  const CartoucheBorder({this.color = Vpn13Tokens.gold, this.width = 1.2, this.point = 14});

  final Color color;
  final double width;
  final double point;

  Path _shape(Rect r, double inset) {
    final rr = r.deflate(inset);
    final pt = math.min(point, rr.height / 2);
    return Path()
      ..moveTo(rr.left + pt, rr.top)
      ..lineTo(rr.right - pt, rr.top)
      ..lineTo(rr.right, rr.center.dy)
      ..lineTo(rr.right - pt, rr.bottom)
      ..lineTo(rr.left + pt, rr.bottom)
      ..lineTo(rr.left, rr.center.dy)
      ..close();
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(width);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _shape(rect, width);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _shape(rect, 0);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color;
    canvas.drawPath(_shape(rect, width / 2), paint);
    canvas.drawPath(_shape(rect, 4), paint..strokeWidth = width * .6..color = color.withValues(alpha: color.a * .6));
  }

  @override
  ShapeBorder scale(double t) => CartoucheBorder(color: color, width: width * t, point: point * t);
}

/// Inscription band used for the salavat and other "carved" lines.
class InscriptionBand extends StatelessWidget {
  const InscriptionBand({super.key, required this.child, this.color, this.fill, this.padding});

  final Widget child;
  final Color? color;
  final Color? fill;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final line = color ?? p.accent.withValues(alpha: .75);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: fill ?? p.surface,
        shape: CartoucheBorder(color: line),
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.symmetric(horizontal: 24, vertical: 9),
        child: child,
      ),
    );
  }
}

// ── Mihrab arch ──────────────────────────────────────────────────────────────

/// Rectangle whose top edge is a shallow pointed Persian arch (کلیل).
class MihrabBorder extends ShapeBorder {
  const MihrabBorder({this.archHeight = 34, this.side = BorderSide.none, this.bottomRadius = 0});

  final double archHeight;
  final BorderSide side;
  final double bottomRadius;

  Path _path(Rect r) {
    final h = math.min(archHeight, r.height / 2);
    final w = r.width;
    final path = Path()..moveTo(r.left, r.bottom - bottomRadius);
    path.lineTo(r.left, r.top + h);
    // Left flank rising to the peak (slight ogee).
    path.cubicTo(r.left + w * .18, r.top + h * .98, r.left + w * .40, r.top + h * .55, r.left + w / 2, r.top);
    path.cubicTo(r.left + w * .60, r.top + h * .55, r.left + w * .82, r.top + h * .98, r.right, r.top + h);
    path.lineTo(r.right, r.bottom - bottomRadius);
    if (bottomRadius > 0) {
      path.quadraticBezierTo(r.right, r.bottom, r.right - bottomRadius, r.bottom);
      path.lineTo(r.left + bottomRadius, r.bottom);
      path.quadraticBezierTo(r.left, r.bottom, r.left, r.bottom - bottomRadius);
    } else {
      path.lineTo(r.right, r.bottom);
      path.lineTo(r.left, r.bottom);
    }
    return path..close();
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.only(top: archHeight);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect.deflate(side.width));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawPath(_path(rect.deflate(side.width / 2)), side.toPaint());
  }

  @override
  ShapeBorder scale(double t) => MihrabBorder(archHeight: archHeight * t, side: side.scale(t), bottomRadius: bottomRadius * t);
}

// ── Octagon tile ─────────────────────────────────────────────────────────────

/// Eight-sided tile shape for badges and medallion buttons.
class OctagonBorder extends ShapeBorder {
  const OctagonBorder({this.side = BorderSide.none});

  final BorderSide side;

  Path _path(Rect r) {
    final cut = r.shortestSide * .29;
    return Path()
      ..moveTo(r.left + cut, r.top)
      ..lineTo(r.right - cut, r.top)
      ..lineTo(r.right, r.top + cut)
      ..lineTo(r.right, r.bottom - cut)
      ..lineTo(r.right - cut, r.bottom)
      ..lineTo(r.left + cut, r.bottom)
      ..lineTo(r.left, r.bottom - cut)
      ..lineTo(r.left, r.top + cut)
      ..close();
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect.deflate(side.width));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawPath(_path(rect.deflate(side.width / 2)), side.toPaint());
  }

  @override
  ShapeBorder scale(double t) => OctagonBorder(side: side.scale(t));
}

// ── Prayer-bead ping meter (تسبیح) ──────────────────────────────────────────

/// Five beads on a thread: more lit beads = lower latency.
class BeadMeter extends StatelessWidget {
  const BeadMeter({super.key, required this.ping, this.testing = false, this.size = 7});

  final int? ping;
  final bool testing;
  final double size;

  static int litFor(int? ping) {
    if (ping == null || ping < 0) return 0;
    if (ping <= 150) return 5;
    if (ping <= 300) return 4;
    if (ping <= 600) return 3;
    if (ping <= 1000) return 2;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final p = Vpn13Palette.of(context);
    final lit = litFor(ping);
    final color = ping == null
        ? p.inkFaint
        : ping! < 0
            ? p.danger
            : lit >= 4
                ? p.success
                : lit == 3
                    ? p.warning
                    : p.danger;
    return SizedBox(
      width: size * 5 + 4 * 3,
      height: size + 4,
      child: CustomPaint(
        painter: _BeadPainter(lit: lit, color: color, idle: p.inkFaint.withValues(alpha: .45), size: size, failed: ping != null && ping! < 0),
      ),
    );
  }
}

class _BeadPainter extends CustomPainter {
  _BeadPainter({required this.lit, required this.color, required this.idle, required this.size, required this.failed});

  final int lit;
  final Color color;
  final Color idle;
  final double size;
  final bool failed;

  @override
  void paint(Canvas canvas, Size s) {
    final y = s.height / 2;
    canvas.drawLine(Offset(0, y), Offset(s.width, y), Paint()..color = idle..strokeWidth = .8);
    for (var i = 0; i < 5; i++) {
      // Beads fill from the reading start (right in RTL).
      final x = s.width - size / 2 - i * (size + 3);
      final on = i < lit;
      canvas.drawCircle(
        Offset(x, y),
        size / 2,
        Paint()
          ..color = on ? color : (failed ? color.withValues(alpha: .25) : idle)
          ..style = on ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_BeadPainter old) => old.lit != lit || old.color != color || old.failed != failed;
}

// ── Astrolabe (اسطرلاب) for live traffic ─────────────────────────────────────

/// Concentric dials: outer arc = download rate, inner arc = upload rate
/// (log scale up to ~100 MB/s), with a rete of star points and a history
/// trace of recent download speed around the rim.
class AstrolabePainter extends CustomPainter {
  AstrolabePainter({
    required this.download,
    required this.upload,
    required this.history,
    required this.downColor,
    required this.upColor,
    required this.line,
    required this.faint,
  });

  final double download;
  final double upload;
  final List<double> history;
  final Color downColor;
  final Color upColor;
  final Color line;
  final Color faint;

  static double norm(double bytesPerSec) {
    if (bytesPerSec <= 0) return 0;
    // 1 KB/s → ~0, 100 MB/s → 1.
    final v = (math.log(bytesPerSec / 1024 + 1) / math.ln10) / 5;
    return v.clamp(0, 1).toDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    const start = math.pi * .75;
    const sweep = math.pi * 1.5;

    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Degree ring.
    final tick = Paint()
      ..color = faint
      ..strokeWidth = 1;
    for (var i = 0; i <= 30; i++) {
      final a = start + sweep * i / 30;
      final long = i % 6 == 0;
      final r1 = r - (long ? 10 : 6);
      canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * r1, c + Offset(math.cos(a), math.sin(a)) * (r - 1), tick);
    }

    // Tracks.
    final outerR = r - 20;
    final innerR = r - 40;
    canvas.drawArc(Rect.fromCircle(center: c, radius: outerR), start, sweep, false, base..color = faint.withValues(alpha: .5)..strokeWidth = 9);
    canvas.drawArc(Rect.fromCircle(center: c, radius: innerR), start, sweep, false, base..strokeWidth = 7);

    final d = norm(download);
    final u = norm(upload);
    if (d > 0) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: outerR), start, sweep * d, false, base..color = downColor..strokeWidth = 9);
    }
    if (u > 0) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: innerR), start, sweep * u, false, base..color = upColor..strokeWidth = 7);
    }

    // Rete: an 8-point star outline in the middle.
    canvas.drawPath(
      starPath(c, innerR - 16, (innerR - 16) * .6),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = line.withValues(alpha: .35)
        ..strokeWidth = 1,
    );

    // History trace along the inner rim of the bottom gap.
    if (history.length > 1) {
      final w = r * 1.1;
      final h = r * .22;
      final origin = c + Offset(-w / 2, r * .78);
      final maxV = history.fold<double>(1, (m, v) => math.max(m, v));
      final trace = Path();
      for (var i = 0; i < history.length; i++) {
        final x = origin.dx + w * i / (history.length - 1);
        final y = origin.dy - h * (history[i] / maxV);
        if (i == 0) {
          trace.moveTo(x, y);
        } else {
          trace.lineTo(x, y);
        }
      }
      canvas.drawPath(
        trace,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round
          ..color = downColor.withValues(alpha: .8),
      );
    }
  }

  @override
  bool shouldRepaint(AstrolabePainter old) =>
      old.download != download || old.upload != upload || old.history != history || old.line != line;
}
