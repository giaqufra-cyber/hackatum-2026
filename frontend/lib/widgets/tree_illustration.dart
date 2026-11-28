import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Illustrated tree that grows and gets decorated: each gift = 1 ornament.
/// When it reaches the threshold it "lights up" with a warm glow and a star.
class TreeIllustration extends StatefulWidget {
  const TreeIllustration({
    super.key,
    required this.ornamentColors,
    required this.threshold,
    this.animateLast = false,
    this.celebrate = false,
  });

  /// One colour per ornament, oldest first.
  final List<Color> ornamentColors;
  final int threshold;

  /// Drop the newest ornament onto the tree.
  final bool animateLast;

  /// Fade in the lit-up glow (tree just crossed the threshold).
  final bool celebrate;

  @override
  State<TreeIllustration> createState() => _TreeIllustrationState();
}

class _TreeIllustrationState extends State<TreeIllustration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
    value: widget.animateLast || widget.celebrate ? 0 : 1,
  );

  @override
  void initState() {
    super.initState();
    if (widget.animateLast || widget.celebrate) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final drop = Curves.bounceOut.transform(
          (_c.value / 0.55).clamp(0.0, 1.0),
        );
        final glow = widget.celebrate
            ? Curves.easeOut.transform(((_c.value - 0.5) / 0.5).clamp(0.0, 1.0))
            : 1.0;
        return CustomPaint(
          painter: _TreePainter(
            colors: widget.ornamentColors,
            threshold: widget.threshold,
            dropProgress: widget.animateLast ? drop : 1,
            glow: glow,
          ),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}

class _TreePainter extends CustomPainter {
  _TreePainter({
    required this.colors,
    required this.threshold,
    required this.dropProgress,
    required this.glow,
  });

  final List<Color> colors;
  final int threshold;
  final double dropProgress;
  final double glow;

  bool get lit => colors.length >= threshold;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    // Tree grows a little with every ornament until the threshold.
    final growth = 0.82 + 0.18 * (colors.length / threshold).clamp(0.0, 1.0);
    final crownR = math.min(w * 0.36, h * 0.34) * growth;
    final crownC = Offset(cx, h * 0.42 + (1 - growth) * h * 0.1);
    final groundY = h * 0.9;

    if (lit && glow > 0) {
      canvas.drawCircle(
        crownC,
        crownR * 1.55,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  RatschColors.gold.withValues(alpha: 0.55 * glow),
                  RatschColors.gold.withValues(alpha: 0),
                ],
              ).createShader(
                Rect.fromCircle(center: crownC, radius: crownR * 1.55),
              ),
      );
    }

    // Ground.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, groundY),
        width: w * 0.62,
        height: h * 0.07,
      ),
      Paint()..color = const Color(0xFFD9CFA8),
    );

    // Trunk with two branches.
    final trunk = Paint()..color = const Color(0xFF7A5634);
    final tw = crownR * 0.2;
    canvas.drawPath(
      Path()
        ..moveTo(cx - tw * 0.9, groundY)
        ..quadraticBezierTo(
          cx - tw * 0.4,
          crownC.dy + crownR * 0.6,
          cx - tw * 0.45,
          crownC.dy,
        )
        ..lineTo(cx + tw * 0.45, crownC.dy)
        ..quadraticBezierTo(
          cx + tw * 0.4,
          crownC.dy + crownR * 0.6,
          cx + tw * 0.9,
          groundY,
        )
        ..close(),
      trunk,
    );

    // Crown: overlapping blobs.
    final dark = Paint()
      ..color = lit ? const Color(0xFF2F6A34) : const Color(0xFF3D6B35);
    final mid = Paint()
      ..color = lit ? const Color(0xFF4C8C3F) : const Color(0xFF5A8A45);
    final light = Paint()..color = const Color(0xFF7FB05A);
    const blobs = [
      (-0.55, 0.15, 0.55),
      (0.55, 0.15, 0.55),
      (0.0, -0.35, 0.6),
      (-0.3, -0.05, 0.6),
      (0.3, -0.05, 0.6),
      (0.0, 0.25, 0.55),
    ];
    for (final (dx, dy, r) in blobs) {
      canvas.drawCircle(crownC + Offset(dx, dy) * crownR, r * crownR, dark);
    }
    for (final (dx, dy, r) in blobs) {
      canvas.drawCircle(
        crownC + Offset(dx * 0.9, dy * 0.9 - 0.06) * crownR,
        r * crownR * 0.85,
        mid,
      );
    }
    canvas.drawCircle(
      crownC + Offset(-0.25, -0.4) * crownR,
      crownR * 0.28,
      light,
    );

    // Ornaments on a golden-angle spiral inside the crown.
    const golden = 2.399963;
    for (var i = 0; i < colors.length; i++) {
      final isNew = i == colors.length - 1;
      final rr =
          crownR *
          0.88 *
          math.sqrt((i + 0.6) / math.max(colors.length, threshold));
      final a = i * golden;
      var p = crownC + Offset(math.cos(a) * rr, math.sin(a) * rr * 0.92);
      if (isNew && dropProgress < 1) {
        p = Offset.lerp(Offset(p.dx, -20), p, dropProgress)!;
      }
      final r = crownR * 0.085;
      if (lit) {
        canvas.drawCircle(
          p,
          r * 2.1,
          Paint()..color = RatschColors.gold.withValues(alpha: 0.35 * glow),
        );
      }
      // String.
      canvas.drawLine(
        p - Offset(0, r * 1.9),
        p - Offset(0, r),
        Paint()
          ..color = const Color(0x99FFFFFF)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(p, r, Paint()..color = colors[i]);
      canvas.drawCircle(
        p - Offset(r * 0.3, r * 0.3),
        r * 0.32,
        Paint()..color = Colors.white.withValues(alpha: 0.6),
      );
    }

    if (lit && glow > 0) {
      _star(
        canvas,
        Offset(cx, crownC.dy - crownR * 1.02),
        crownR * 0.16 * glow,
      );
    }
  }

  void _star(Canvas canvas, Offset c, double r) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final rr = i.isEven ? r : r * 0.45;
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = RatschColors.gold);
  }

  @override
  bool shouldRepaint(covariant _TreePainter old) =>
      old.colors.length != colors.length ||
      old.dropProgress != dropProgress ||
      old.glow != glow;
}

/// Dashed circle (GPS proximity radius).
class DashedCirclePainter extends CustomPainter {
  DashedCirclePainter({required this.color, this.dashes = 36});

  final Color color;
  final int dashes;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final sweep = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect.deflate(1), i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dashes != dashes;
}

/// Deterministic QR-like pattern for a code (visual only; merchants can also
/// type the code).
class PseudoQr extends StatelessWidget {
  const PseudoQr(this.data, {super.key, this.size = 120});
  final String data;
  final double size;

  /// Dark on white in both looks, like a real code (and with a white margin
  /// on a dark card), so it stays easy to scan.
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(size / 21),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(size / 21),
    ),
    child: CustomPaint(size: Size.square(size), painter: _QrPainter(data)),
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.data);
  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 21;
    final cell = size.width / n;
    final ink = Paint()..color = const Color(0xFF1C2A1F);
    final rnd = math.Random(data.hashCode);
    bool finder(int x, int y) {
      bool inBox(int ox, int oy) =>
          x >= ox && x < ox + 7 && y >= oy && y < oy + 7;
      return inBox(0, 0) || inBox(n - 7, 0) || inBox(0, n - 7);
    }

    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final bit = rnd.nextBool();
        if (finder(x, y)) continue;
        if (bit)
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), ink);
      }
    }
    for (final (ox, oy) in [(0, 0), (n - 7, 0), (0, n - 7)]) {
      final o = Offset(ox * cell, oy * cell);
      canvas.drawRect(o & Size(cell * 7, cell * 7), ink);
      canvas.drawRect(
        (o + Offset(cell, cell)) & Size(cell * 5, cell * 5),
        Paint()..color = Colors.white,
      );
      canvas.drawRect(
        (o + Offset(cell * 2, cell * 2)) & Size(cell * 3, cell * 3),
        ink,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter old) => old.data != data;
}
