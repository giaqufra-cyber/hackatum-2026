import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../data/geo.dart';
import '../theme.dart';

/// Offline street map of Munich, bundled in the app (assets/map/munich.bin,
/// built from OpenStreetMap by tool/build_munich_map.py). No tile server or
/// API key needed.
class MunichBasemap {
  MunichBasemap._();
  static final instance = MunichBasemap._();

  static const asset = 'assets/map/munich.bin';
  static const _cellM = 1500.0;

  /// Becomes true once the map data is parsed; painters repaint on it.
  final ValueNotifier<bool> loaded = ValueNotifier(false);
  Future<void>? _loading;

  /// Per feature class: paths grouped into grid cells (for culling).
  final Map<int, List<_Cell>> _layers = {};

  void ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final data = await rootBundle.load(asset);
      _parse(data);
      loaded.value = true;
    } catch (e) {
      debugPrint('MunichBasemap: could not load $asset: $e');
    }
  }

  void _parse(ByteData d) {
    if (String.fromCharCodes(d.buffer.asUint8List(d.offsetInBytes, 4)) !=
        'MUC1') {
      throw const FormatException('bad map file');
    }
    final south = d.getFloat64(4, Endian.little);
    final west = d.getFloat64(12, Endian.little);
    final north = d.getFloat64(20, Endian.little);
    final east = d.getFloat64(28, Endian.little);
    final count = d.getUint32(36, Endian.little);
    var o = 40;

    final cells = <int, Map<(int, int), _Cell>>{};
    for (var f = 0; f < count; f++) {
      final cls = d.getUint8(o);
      final rings = d.getUint16(o + 1, Endian.little);
      o += 3;
      final polygon = cls < 10;
      final path = Path()..fillType = PathFillType.evenOdd;
      var bounds = Rect.zero;
      for (var r = 0; r < rings; r++) {
        final n = d.getUint32(o, Endian.little);
        o += 4;
        final pts = List<Offset>.filled(n, Offset.zero);
        for (var i = 0; i < n; i++) {
          final qx = d.getUint16(o, Endian.little);
          final qy = d.getUint16(o + 2, Endian.little);
          o += 4;
          pts[i] = WorldProjection.toMeters(
            north - qy / 65535 * (north - south),
            west + qx / 65535 * (east - west),
          );
        }
        path.addPolygon(pts, polygon);
        final b = _bounds(pts);
        bounds = r == 0 ? b : bounds.expandToInclude(b);
      }
      final key = (
        (bounds.center.dx / _cellM).floor(),
        (bounds.center.dy / _cellM).floor(),
      );
      final cell = cells
          .putIfAbsent(cls, () => {})
          .putIfAbsent(key, () => _Cell(bounds));
      cell.path.addPath(path, Offset.zero);
      cell.bounds = cell.bounds.expandToInclude(bounds);
    }
    for (final e in cells.entries) {
      _layers[e.key] = e.value.values.toList();
    }
  }

  static Rect _bounds(List<Offset> pts) {
    var l = double.infinity, t = double.infinity;
    var r = -double.infinity, b = -double.infinity;
    for (final p in pts) {
      l = math.min(l, p.dx);
      t = math.min(t, p.dy);
      r = math.max(r, p.dx);
      b = math.max(b, p.dy);
    }
    return Rect.fromLTRB(l, t, r, b);
  }

  // Feature classes (see tool/build_munich_map.py).
  static const _water = 0, _park = 1, _forest = 2, _farmland = 3;
  static const _river = 10, _stream = 11, _rail = 30;
  static const _motorway = 20, _primary = 21, _secondary = 22;
  static const _tertiary = 23, _minor = 24;

  static Color get land =>
      RatschColors.dark ? const Color(0xFF161E18) : const Color(0xFFF3F0E6);

  /// [light] in the light look, [night] in the dark one.
  static Color _c(int light, int night) =>
      Color(RatschColors.dark ? night : light);

  /// Paints the map for a view whose top-left corner is [worldTopLeft]
  /// (world metres, see [WorldProjection]) at [mpp] metres per pixel.
  void paint(Canvas canvas, Size size, Offset worldTopLeft, double mpp) {
    canvas.drawRect(Offset.zero & size, Paint()..color = land);
    if (!loaded.value) return;

    final view = Rect.fromLTWH(
      worldTopLeft.dx,
      worldTopLeft.dy,
      size.width * mpp,
      size.height * mpp,
    );
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(1 / mpp);
    canvas.translate(-worldTopLeft.dx, -worldTopLeft.dy);

    void fill(int cls, Color color) {
      final p = Paint()
        ..color = color
        ..isAntiAlias = mpp < 20;
      for (final c in _layers[cls] ?? const <_Cell>[]) {
        if (c.bounds.overlaps(view)) canvas.drawPath(c.path, p);
      }
    }

    /// Stroke [widthM] metres wide, but at least [minPx] screen pixels.
    void line(int cls, Color color, double widthM, double minPx) {
      final p = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(widthM, minPx * mpp)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (final c in _layers[cls] ?? const <_Cell>[]) {
        if (c.bounds.overlaps(view)) canvas.drawPath(c.path, p);
      }
    }

    // Land cover and water.
    fill(_farmland, _c(0xFFEDEFD9, 0xFF1A231C));
    fill(_park, RatschColors.mapPatch);
    fill(_forest, _c(0xFFB5D29F, 0xFF2A3D2C));
    fill(_water, RatschColors.river);
    if (mpp < 20) line(_stream, RatschColors.river, 3, 1);
    line(_river, RatschColors.river, 12, 1.5);
    if (mpp < 15) line(_rail, _c(0xFFB9B4A8, 0xFF4A4F48), 2, 1);

    // Roads: grey casing when zoomed in, white / cream fill on top.
    final roads = [
      if (mpp < 8) (_minor, _c(0xFFFFFFFF, 0xFF333B35), 7.0, 1.0),
      if (mpp < 25) (_tertiary, _c(0xFFFFFFFF, 0xFF333B35), 10.0, 1.0),
      (_secondary, _c(0xFFFFFBEA, 0xFF3D4438), 12.0, 1.2),
      (_primary, _c(0xFFFCEBC2, 0xFF55513A), 14.0, 1.5),
      (_motorway, _c(0xFFF6D08F, 0xFF6B5A35), 18.0, 2.0),
    ];
    if (mpp < 4) {
      for (final (cls, _, w, minPx) in roads) {
        line(cls, _c(0xFFD9D3C4, 0xFF242B26), w + 2.5 * mpp, minPx + 1.5);
      }
    }
    for (final (cls, color, w, minPx) in roads) {
      line(cls, color, w, minPx);
    }
    canvas.restore();
  }
}

class _Cell {
  _Cell(this.bounds);
  Rect bounds;
  final Path path = Path()..fillType = PathFillType.evenOdd;
}

/// Paints [MunichBasemap] for a view given in world metres.
class MunichBasemapPainter extends CustomPainter {
  MunichBasemapPainter({required this.worldTopLeft, required this.mpp})
    : dark = RatschColors.dark,
      super(repaint: MunichBasemap.instance.loaded) {
    MunichBasemap.instance.ensureLoaded();
  }

  /// World metres at the canvas' top-left corner.
  final Offset worldTopLeft;

  /// Metres per logical pixel.
  final double mpp;

  /// Painted in the dark look.
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) =>
      MunichBasemap.instance.paint(canvas, size, worldTopLeft, mpp);

  @override
  bool shouldRepaint(covariant MunichBasemapPainter old) =>
      old.worldTopLeft != worldTopLeft || old.mpp != mpp || old.dark != dark;
}

/// Required map credit (OpenStreetMap data, ODbL).
class MapAttribution extends StatelessWidget {
  const MapAttribution({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        color: Colors.white.withValues(alpha: 0.75),
        child: const Text(
          '© OpenStreetMap contributors',
          style: TextStyle(fontSize: 11, color: Color(0xFF555555)),
        ),
      ),
    );
  }
}
