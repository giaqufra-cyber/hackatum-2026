import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/geo.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';

/// Maps lat/lon onto a canvas of [size], keeping Munich's aspect ratio.
class MapProjection {
  MapProjection(this.size) {
    final widthKm = (munichEast - munichWest) * _kx;
    final heightKm = (munichNorth - munichSouth) * _ky;
    _s = math.min(size.width / widthKm, size.height / heightKm);
    _ox = (size.width - widthKm * _s) / 2;
    _oy = (size.height - heightKm * _s) / 2;
  }

  static const _kx = 74.33; // km per degree longitude at 48.15°N
  static const _ky = 111.2;

  final Size size;
  late final double _s;
  late final double _ox;
  late final double _oy;

  /// Pixels per kilometre at zoom 1.
  double get pxPerKm => _s;

  Offset project(double lat, double lon) => Offset(
    _ox + (lon - munichWest) * _kx * _s,
    _oy + (munichNorth - lat) * _ky * _s,
  );
}

/// Which trees a filter highlights; the rest are drawn faint.
typedef TreeFilter = bool Function(RatschTree t);

/// Painter for the city map with all Ratsch-Bäume. Individual dots when
/// zoomed in, numbered clusters when zoomed out.
class MunichMapPainter extends CustomPainter {
  MunichMapPainter({
    required this.store,
    required this.points,
    required this.order,
    double zoom = 1.6,
    double reveal = 1,
    this.transform,
    this.revealAnimation,
    this.filter,
    this.selectedId,
    this.clusters = true,
  }) : _zoom = zoom,
       _reveal = reveal,
       super(
         repaint: Listenable.merge([
           if (transform != null) transform,
           if (revealAnimation != null) revealAnimation,
         ]),
       );

  final RatschStore store;

  /// Projected position per tree (same index as store.trees).
  final List<Offset> points;

  /// Reveal order (indices into store.trees), nearest to the user first.
  final List<int> order;

  /// Live sources for zoom and reveal; read on every paint.
  final TransformationController? transform;
  final Animation<double>? revealAnimation;
  final double _zoom;
  final double _reveal;

  double get zoom => transform?.value.getMaxScaleOnAxis() ?? _zoom;
  double get reveal => revealAnimation?.value ?? _reveal;
  final TreeFilter? filter;
  final String? selectedId;
  final bool clusters;

  static const clusterBelowZoom = 1.25;

  @override
  void paint(Canvas canvas, Size size) {
    final proj = MapProjection(size);
    _base(canvas, size, proj);

    final revealing = reveal < 1;
    if (clusters && !revealing && zoom < clusterBelowZoom) {
      _clusters(canvas);
    } else {
      _dots(canvas, revealing);
    }
    _markers(canvas, proj);
  }

  Path _poly(List<LatLon> pts, MapProjection proj, {bool close = true}) {
    final path = Path();
    for (var i = 0; i < pts.length; i++) {
      final p = proj.project(pts[i].lat, pts[i].lon);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    if (close) path.close();
    return path;
  }

  void _base(Canvas canvas, Size size, MapProjection proj) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFEDEBE0),
    );
    final city = _poly(munichOutline, proj);
    canvas.drawPath(city, Paint()..color = RatschColors.mapGround);
    canvas.drawPath(
      city,
      Paint()
        ..color = RatschColors.sandDark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 / zoom,
    );
    canvas.drawPath(
      _poly(englischerGarten, proj),
      Paint()..color = RatschColors.mapPatch,
    );

    // Mittlerer Ring.
    final ringC = proj.project(48.1400, 11.5700);
    final kmPx = proj.pxPerKm;
    canvas.drawOval(
      Rect.fromCenter(center: ringC, width: 8.6 * kmPx, height: 7.4 * kmPx),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 / zoom,
    );
    canvas.drawPath(
      _poly(isar, proj, close: false),
      Paint()
        ..color = RatschColors.river
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.2, 0.12 * kmPx)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  Color _colorFor(RatschTree t) =>
      RatschColors.activity[store.activityLevel(t)];

  void _dots(Canvas canvas, bool revealing) {
    final n = revealing ? (order.length * reveal).round() : order.length;
    // Constant on-screen size that grows a bit when zooming in.
    final r = (1.6 + math.min(zoom, 10) * 0.45) / zoom;
    final paint = Paint();
    final glow = Paint();
    final faint = Paint()..color = const Color(0x33809070);
    for (var k = 0; k < n; k++) {
      final i = order[k];
      final t = store.trees[i];
      final p = points[i];
      if (filter != null && !filter!(t)) {
        canvas.drawCircle(p, r * 0.7, faint);
        continue;
      }
      final level = store.activityLevel(t);
      if (level == 3) {
        glow.color = RatschColors.gold.withValues(alpha: 0.45);
        canvas.drawCircle(p, r * 2.2, glow);
      }
      paint.color = _colorFor(t);
      canvas.drawCircle(p, r, paint);
      if (!t.hasPartner && zoom > 5) {
        canvas.drawCircle(
          p,
          r * 1.45,
          Paint()
            ..color = RatschColors.warn
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1 / zoom,
        );
      }
    }
  }

  void _clusters(Canvas canvas) {
    final cell = 30 / zoom;
    final buckets = <(int, int), List<int>>{};
    for (var i = 0; i < points.length; i++) {
      final t = store.trees[i];
      if (filter != null && !filter!(t)) continue;
      final p = points[i];
      buckets.putIfAbsent((p.dx ~/ cell, p.dy ~/ cell), () => []).add(i);
    }
    for (final idx in buckets.values) {
      var sum = Offset.zero;
      var level = 0.0;
      for (final i in idx) {
        sum += points[i];
        level += store.activityLevel(store.trees[i]);
      }
      final c = sum / idx.length.toDouble();
      final avg = level / idx.length;
      final color = Color.lerp(
        RatschColors.activity[1],
        RatschColors.activity[2],
        (avg / 1.2).clamp(0.0, 1.0),
      )!;
      final r = (5 + math.sqrt(idx.length) * 2.2) / zoom;
      canvas.drawCircle(c, r + 1.5 / zoom, Paint()..color = Colors.white);
      canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: 0.9));
      if (idx.length > 1) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${idx.length}',
            style: TextStyle(
              color: Colors.white,
              fontSize: 8.5 / zoom,
              fontWeight: FontWeight.w800,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
      }
    }
  }

  void _markers(Canvas canvas, MapProjection proj) {
    // User position.
    final u = proj.project(store.userLocation.lat, store.userLocation.lon);
    canvas.drawCircle(u, 9 / zoom, Paint()..color = const Color(0x334A8FC9));
    canvas.drawCircle(u, 5 / zoom, Paint()..color = Colors.white);
    canvas.drawCircle(u, 3.6 / zoom, Paint()..color = const Color(0xFF2F74C0));

    // Named pilot trees get labels when zoomed in.
    if (zoom >= 4 && reveal >= 1) {
      for (var i = 0; i < store.trees.length; i++) {
        final t = store.trees[i];
        if (t.story == null) continue;
        _label(canvas, points[i], t.name, t.id == store.adoptedTreeId);
      }
    }

    final adopted = store.adoptedTree;
    if (adopted != null) {
      final p = points[store.trees.indexOf(adopted)];
      _icon(
        canvas,
        p - Offset(0, 11 / zoom),
        Icons.favorite,
        11 / zoom,
        const Color(0xFFC0504D),
      );
    }

    if (selectedId != null) {
      final i = store.trees.indexWhere((t) => t.id == selectedId);
      if (i >= 0) {
        final p = points[i];
        canvas.drawCircle(
          p,
          9 / zoom,
          Paint()
            ..color = RatschColors.forestDark
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5 / zoom,
        );
      }
    }
  }

  void _label(Canvas canvas, Offset p, String text, bool adopted) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.white,
          fontSize: 10 / zoom,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final pad = 4 / zoom;
    final rect = Rect.fromCenter(
      center: p - Offset(0, 14 / zoom),
      width: tp.width + pad * 2,
      height: tp.height + pad,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(6 / zoom)),
      Paint()
        ..color = adopted ? const Color(0xFFC0504D) : RatschColors.forestDark,
    );
    tp.paint(canvas, rect.topLeft + Offset(pad, pad / 2));
  }

  void _icon(Canvas canvas, Offset c, IconData icon, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: size,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant MunichMapPainter old) => true;
}

/// Precomputes projected tree positions for a canvas size.
class MapGeometry {
  MapGeometry(RatschStore store, this.size) : projection = MapProjection(size) {
    points = [for (final t in store.trees) projection.project(t.lat, t.lon)];
    order = List.generate(store.trees.length, (i) => i)
      ..sort((a, b) {
        final ta = store.trees[a];
        final tb = store.trees[b];
        return store.distanceToM(ta).compareTo(store.distanceToM(tb));
      });
  }

  final Size size;
  final MapProjection projection;
  late final List<Offset> points;
  late final List<int> order;

  /// Index of the tree nearest to [p] within [maxDist] canvas pixels.
  int? hit(Offset p, double maxDist) {
    int? best;
    var bestD = maxDist * maxDist;
    for (var i = 0; i < points.length; i++) {
      final d = (points[i] - p).distanceSquared;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }
}

/// Small read-only map (e.g. the dashboard heatmap).
class StaticCityMap extends StatelessWidget {
  const StaticCityMap({super.key, this.filter});
  final TreeFilter? filter;

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final geo = MapGeometry(store, c.biggest);
        return CustomPaint(
          size: c.biggest,
          painter: MunichMapPainter(
            store: store,
            points: geo.points,
            order: geo.order,
            zoom: 1.6,
            reveal: 1,
            filter: filter,
            clusters: false,
          ),
        );
      },
    );
  }
}

/// Short label for the partner state of a tree.
String partnerLabel(RatschStore store, RatschTree t) {
  if (!t.hasPartner) return 'Looking for a partner shop';
  final s = store.shopsFor(t).first;
  return '${s.kind.label}: ${s.name}';
}

extension ShopDistance on RatschStore {
  double shopDistanceM(RatschTree t, PartnerShop s) =>
      haversineM(t.lat, t.lon, s.lat, s.lon);
}
