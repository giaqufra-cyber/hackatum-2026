import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Stylised park map background (Englischer Garten look): green ground,
/// lighter meadow patches, white paths and a diagonal river.
class MapMockPainter extends CustomPainter {
  const MapMockPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    canvas.drawRect(Offset.zero & size, Paint()..color = WurzelColors.mapGround);

    final patch = Paint()..color = WurzelColors.mapPatch;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.05, h * 0.08, w * 0.3, h * 0.22),
        const Radius.circular(18),
      ),
      patch,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.12, h * 0.62, w * 0.36, h * 0.25),
        const Radius.circular(22),
      ),
      patch,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.55, h * 0.12, w * 0.2, h * 0.18),
        const Radius.circular(16),
      ),
      patch,
    );

    // River: a soft band from top-right to bottom-right.
    final river = Path()
      ..moveTo(w * 0.92, -10)
      ..cubicTo(w * 0.86, h * 0.35, w * 0.82, h * 0.6, w * 0.74, h + 10);
    canvas.drawPath(
      river,
      Paint()
        ..color = WurzelColors.river
        ..style = PaintingStyle.stroke
        ..strokeWidth = 26
        ..strokeCap = StrokeCap.round,
    );

    // Paths.
    final road = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    final minor = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(Offset(-10, h * 0.42), Offset(w + 10, h * 0.30), road);
    canvas.drawLine(Offset(w * 0.30, -10), Offset(w * 0.18, h + 10), road);
    canvas.drawLine(Offset(-10, h * 0.78), Offset(w * 0.7, h * 0.66), minor);
    canvas.drawLine(Offset(w * 0.55, -10), Offset(w * 0.66, h + 10), minor);
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.05, h * 0.15)
        ..quadraticBezierTo(w * 0.4, h * 0.05, w * 0.6, h * 0.2),
      minor,
    );
  }

  @override
  bool shouldRepaint(covariant MapMockPainter oldDelegate) => false;
}

/// Dashed circle used for the unlock radius around a tree.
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

/// Dashed rounded-rect border.
class DashedRRectPainter extends CustomPainter {
  DashedRRectPainter({required this.color, this.radius = 12});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.75),
          Radius.circular(radius),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
        d += 9;
      }
    }
  }

  @override
  bool shouldRepaint(covariant DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// Small white label chip shown on the map ("Englischer Garten", "Seehaus").
class MapLabel extends StatelessWidget {
  const MapLabel(this.text, {super.key, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(color: Color(0x14000000), blurRadius: 4, offset: Offset(0, 1)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: WurzelColors.forest),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: WurzelColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}
