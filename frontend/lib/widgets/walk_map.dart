import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/geo.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import 'munich_map.dart' show TreeFilter;
import 'munich_basemap.dart';
import 'tree_illustration.dart' show DashedCirclePainter;

/// Where the map looks: centre in world metres + metres per screen pixel.
class WalkMapController extends ChangeNotifier {
  WalkMapController({LatLon? center, double metersPerPixel = 0.9})
    : _center = center == null
          ? Offset.zero
          : WorldProjection.toMeters(center.lat, center.lon),
      _mpp = metersPerPixel;

  /// Street level … greater Munich area.
  static const minMpp = 0.3;
  static const maxMpp = 160.0;

  /// Zoom that fits the city of Munich.
  static const cityMpp = 70.0;

  /// Below this zoom trees are drawn as pins, above it as small dots.
  static const pinMaxMpp = 6.0;

  Offset _center;
  double _mpp;

  Offset get center => _center;
  double get metersPerPixel => _mpp;

  void _set(Offset center, double mpp) {
    final b = WorldProjection.regionBounds;
    _center = Offset(
      center.dx.clamp(b.left, b.right),
      center.dy.clamp(b.top, b.bottom),
    );
    _mpp = mpp.clamp(minMpp, maxMpp);
    notifyListeners();
  }

  void jumpTo(LatLon p, {double? metersPerPixel}) =>
      _set(WorldProjection.toMeters(p.lat, p.lon), metersPerPixel ?? _mpp);

  void showWholeCity() => _set(WorldProjection.munichBounds.center, cityMpp);

  /// Zoom by [factor] (>1 = closer) around the screen centre.
  void zoomBy(double factor) => _set(_center, _mpp / factor);
}

class _Camera {
  _Camera(this.center, this.mpp, this.size);
  final Offset center;
  final double mpp;
  final Size size;

  Offset toScreen(Offset m) => (m - center) / mpp + size.center(Offset.zero);
  Offset toWorld(Offset s) => (s - size.center(Offset.zero)) * mpp + center;
  Offset latLon(double lat, double lon) =>
      toScreen(WorldProjection.toMeters(lat, lon));
  Rect get worldRect => Rect.fromCenter(
    center: center,
    width: size.width * mpp,
    height: size.height * mpp,
  );
}

/// Walkable street-level map of Munich in the Ratsch-Baum park style.
///
/// * Drag / pinch / mouse wheel / double-tap to move around (limited to the Munich area).
/// * Only trees within [RatschStore.reachM] of you can be tapped.
/// * Your position follows the phone GPS; without a live fix (demo), long-press
///   the map to walk there.
class WalkMap extends StatefulWidget {
  const WalkMap({
    super.key,
    required this.controller,
    required this.onOpenTree,
    this.filter,
    this.reveal,
    this.demoWalk = true,
  });

  final WalkMapController controller;
  final ValueChanged<RatschTree> onOpenTree;
  final TreeFilter? filter;

  /// 0…1: share of trees shown, nearest first (map "activation" animation).
  final Animation<double>? reveal;

  /// Demo: hold the map for [demoHoldDuration] to walk there. This also
  /// overrides a live GPS fix until `RatschStore.resumeGps`.
  final bool demoWalk;

  static const demoHoldDuration = Duration(seconds: 1);

  @override
  State<WalkMap> createState() => _WalkMapState();
}

class _WalkMapState extends State<WalkMap> with SingleTickerProviderStateMixin {
  late final AnimationController _walk = AnimationController(vsync: this)
    ..addListener(_onWalkTick);
  Offset _walkFrom = Offset.zero;
  Offset _walkTo = Offset.zero;

  // Gesture start state.
  Offset _startCenter = Offset.zero;
  double _startMpp = 1;
  Offset _startFocal = Offset.zero;
  Size _size = Size.zero;

  WalkMapController get _ctl => widget.controller;

  @override
  void dispose() {
    _walk.dispose();
    super.dispose();
  }

  // Two-finger pinch, tracked from raw touches so it never loses the gesture
  // arena to long-press / double-tap.
  final Map<int, Offset> _touches = {};
  bool _pinching = false;
  bool _hadMultiTouch = false;
  Offset _pinchStartCenter = Offset.zero;
  double _pinchStartMpp = 1;
  Offset _pinchStartFocal = Offset.zero;
  double _pinchStartSpan = 1;

  (Offset, double) _focalAndSpan() {
    final pts = _touches.values.take(2).toList();
    return ((pts[0] + pts[1]) / 2, (pts[0] - pts[1]).distance);
  }

  void _beginPinch() {
    final (focal, span) = _focalAndSpan();
    _pinching = true;
    _hadMultiTouch = true;
    _pinchStartCenter = _ctl.center;
    _pinchStartMpp = _ctl.metersPerPixel;
    _pinchStartFocal = focal;
    _pinchStartSpan = math.max(span, 1);
    _walk.stop();
  }

  void _onPointerDown(PointerDownEvent e) {
    if (e.kind != PointerDeviceKind.touch) return;
    _touches[e.pointer] = e.localPosition;
    if (_touches.length == 2) _beginPinch();
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (!_touches.containsKey(e.pointer)) return;
    _touches[e.pointer] = e.localPosition;
    if (!_pinching || _touches.length < 2) return;
    final (focal, span) = _focalAndSpan();
    final mpp = (_pinchStartMpp * _pinchStartSpan / math.max(span, 1)).clamp(
      WalkMapController.minMpp,
      WalkMapController.maxMpp,
    );
    // Keep the world point between the fingers between the fingers.
    final anchor = _Camera(
      _pinchStartCenter,
      _pinchStartMpp,
      _size,
    ).toWorld(_pinchStartFocal);
    _ctl._set(anchor - (focal - _size.center(Offset.zero)) * mpp, mpp);
  }

  void _onPointerEnd(PointerEvent e) {
    if (_touches.remove(e.pointer) == null) return;
    if (_touches.length >= 2) {
      _beginPinch(); // a third finger lifted: continue with the other two
    } else {
      _pinching = false;
    }
    if (_touches.isEmpty) _hadMultiTouch = false;
  }

  void _onScaleStart(ScaleStartDetails d) {
    _startCenter = _ctl.center;
    _startMpp = _ctl.metersPerPixel;
    _startFocal = d.localFocalPoint;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (_pinching) return; // touch pinch is handled by the raw listener
    final mpp = (_startMpp / d.scale).clamp(
      WalkMapController.minMpp,
      WalkMapController.maxMpp,
    );
    // Keep the world point that was under the fingers under the fingers.
    final anchor = _Camera(_startCenter, _startMpp, _size).toWorld(_startFocal);
    final center =
        anchor - (d.localFocalPoint - _size.center(Offset.zero)) * mpp;
    _ctl._set(center, mpp);
  }

  void _onWheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final cam = _Camera(_ctl.center, _ctl.metersPerPixel, _size);
    final anchor = cam.toWorld(e.localPosition);
    final mpp = (cam.mpp * math.exp(e.scrollDelta.dy / 400)).clamp(
      WalkMapController.minMpp,
      WalkMapController.maxMpp,
    );
    _ctl._set(
      anchor - (e.localPosition - _size.center(Offset.zero)) * mpp,
      mpp,
    );
  }

  Offset? _doubleTapPos;

  /// Double-tap zooms in 2x around the tapped point.
  void _onDoubleTap() {
    final pos = _doubleTapPos ?? _size.center(Offset.zero);
    final cam = _Camera(_ctl.center, _ctl.metersPerPixel, _size);
    final anchor = cam.toWorld(pos);
    final mpp = (cam.mpp / 2).clamp(
      WalkMapController.minMpp,
      WalkMapController.maxMpp,
    );
    _ctl._set(anchor - (pos - _size.center(Offset.zero)) * mpp, mpp);
  }

  void _walkHere(Offset screenPos) {
    // Demo: the held position wins over GPS until "back to you".
    final store = RatschScope.read(context)..startDemoPosition();
    final cam = _Camera(_ctl.center, _ctl.metersPerPixel, _size);
    _walkFrom = WorldProjection.toMeters(
      store.userLocation.lat,
      store.userLocation.lon,
    );
    _walkTo = cam.toWorld(screenPos);
    final dist = (_walkTo - _walkFrom).distance;
    _walk
      ..duration = Duration(
        milliseconds: (300 + dist * 1.2).clamp(300, 2500).round(),
      )
      ..forward(from: 0);
  }

  void _onWalkTick() {
    final t = Curves.easeInOut.transform(_walk.value);
    RatschScope.read(
      context,
    ).moveUser(WorldProjection.toLatLon(Offset.lerp(_walkFrom, _walkTo, t)!));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        _size = c.biggest;
        return Listener(
          onPointerSignal: _onWheel,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerEnd,
          onPointerCancel: _onPointerEnd,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onDoubleTapDown: (d) => _doubleTapPos = d.localPosition,
            onDoubleTap: _onDoubleTap,
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                if (widget.demoWalk)
                  LongPressGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        LongPressGestureRecognizer
                      >(
                        () => LongPressGestureRecognizer(
                          duration: WalkMap.demoHoldDuration,
                        ),
                        (r) => r.onLongPressStart = (d) {
                          if (!_hadMultiTouch) _walkHere(d.localPosition);
                        },
                      ),
              },
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  _ctl,
                  if (widget.reveal != null) widget.reveal!,
                ]),
                builder: (context, _) => _buildMap(context),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMap(BuildContext context) {
    final store = RatschScope.of(context);
    final cam = _Camera(_ctl.center, _ctl.metersPerPixel, _size);

    // Ask the store (later: the API) for the trees in view, plus a margin.
    final view = cam.worldRect.inflate(60 * cam.mpp);
    final nw = WorldProjection.toLatLon(view.topLeft);
    final se = WorldProjection.toLatLon(view.bottomRight);
    var trees = store.treesInBox(
      south: se.lat,
      west: nw.lon,
      north: nw.lat,
      east: se.lon,
    );

    final reveal = widget.reveal?.value ?? 1;
    if (reveal < 1) {
      trees =
          (trees.toList()..sort(
                (a, b) => store.distanceToM(a).compareTo(store.distanceToM(b)),
              ))
              .take((trees.length * reveal).round())
              .toList();
    }

    final user = cam.latLon(store.userLocation.lat, store.userLocation.lon);
    final reachPx = math.max(RatschStore.reachM / cam.mpp, 8.0);
    final pins = cam.mpp <= WalkMapController.pinMaxMpp;

    // Draw south-most last so pins overlap naturally.
    final sorted = trees.toList()..sort((a, b) => b.lat.compareTo(a.lat));

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: MunichBasemapPainter(
              worldTopLeft: cam.worldRect.topLeft,
              mpp: cam.mpp,
            ),
          ),
        ),
        Positioned.fill(
          child: CustomPaint(
            painter: _GroundPainter(
              camera: cam,
              dots: pins
                  ? const []
                  : [
                      for (final t in trees)
                        (
                          cam.latLon(t.lat, t.lon),
                          widget.filter == null || widget.filter!(t)
                              ? RatschColors.activity[store.activityLevel(t)]
                              : const Color(0x33809070),
                        ),
                    ],
            ),
          ),
        ),
        ..._placeLabels(cam),
        // Reach circle around you.
        Positioned(
          left: user.dx - reachPx,
          top: user.dy - reachPx,
          width: reachPx * 2,
          height: reachPx * 2,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: RatschColors.forest.withValues(alpha: 0.08),
              ),
              child: CustomPaint(
                painter: DashedCirclePainter(
                  color: RatschColors.forest.withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
        ),
        if (pins)
          for (final t in sorted)
            _positionedPin(
              cam.latLon(t.lat, t.lon),
              _MapPin(
                tree: t,
                level: store.activityLevel(t),
                inReach: store.inReach(t),
                dimmed: widget.filter != null && !widget.filter!(t),
                showName: cam.mpp < 2.5 && t.story != null,
                onTap: () => widget.onOpenTree(t),
              ),
            ),
        Positioned(
          left: user.dx - 22,
          top: user.dy - 22,
          child: const IgnorePointer(child: _UserDot()),
        ),
      ],
    );
  }

  /// Anchors a pin's bottom-centre circle on [p].
  Widget _positionedPin(Offset p, _MapPin pin) {
    return Positioned(
      key: ValueKey(pin.tree.id),
      left: p.dx - 70,
      top: p.dy - _MapPin.anchorFromTop(pin),
      width: 140,
      child: Center(child: pin),
    );
  }

  List<Widget> _placeLabels(_Camera cam) {
    if (cam.mpp < 1.2 || cam.mpp > 20) return const [];
    final out = <Widget>[];
    void add(String text, double lat, double lon, {IconData? icon}) {
      final p = cam.latLon(lat, lon);
      if (!(Offset.zero & cam.size).inflate(80).contains(p)) return;
      out.add(
        Positioned(
          left: p.dx,
          top: p.dy,
          child: IgnorePointer(
            child: FractionalTranslation(
              translation: const Offset(-0.5, -0.5),
              child: _MapLabel(text, icon: icon),
            ),
          ),
        ),
      );
    }

    for (final d in districts) {
      add(d.name, d.lat, d.lon);
    }
    add('Englischer Garten', 48.164, 11.597, icon: Icons.place);
    return out;
  }
}

class _MapPin extends StatelessWidget {
  const _MapPin({
    required this.tree,
    required this.level,
    required this.inReach,
    required this.dimmed,
    required this.showName,
    required this.onTap,
  });

  final RatschTree tree;
  final int level;
  final bool inReach;
  final bool dimmed;
  final bool showName;
  final VoidCallback onTap;

  static const _labelH = 21.0;
  double get size => inReach ? 34 : 24;
  bool get hasLabel => inReach || showName;

  /// Distance from the widget's top to the pin circle's centre.
  static double anchorFromTop(_MapPin p) =>
      (p.hasLabel ? _labelH : 0) + p.size / 2;

  @override
  Widget build(BuildContext context) {
    final color = RatschColors.activity[level];
    final pin = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasLabel)
          SizedBox(
            height: _labelH,
            child: Align(
              alignment: Alignment.topCenter,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: inReach ? RatschColors.forestDark : Colors.white,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: const [
                    BoxShadow(color: Color(0x22000000), blurRadius: 3),
                  ],
                ),
                child: Text(
                  inReach ? '${tree.name} · tap to open' : tree.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: inReach ? Colors.white : RatschColors.ink,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: inReach ? RatschColors.forest : Colors.white,
            shape: BoxShape.circle,
            border: Border.all(
              color: inReach ? Colors.white : color,
              width: inReach ? 2.5 : 2,
            ),
            boxShadow: [
              if (level == 3)
                BoxShadow(
                  color: RatschColors.gold.withValues(alpha: 0.7),
                  blurRadius: 10,
                  spreadRadius: 2,
                )
              else
                const BoxShadow(color: Color(0x26000000), blurRadius: 5),
            ],
          ),
          child: Icon(
            level == 3 ? Icons.auto_awesome : Icons.park,
            size: size * 0.55,
            color: inReach ? Colors.white : color,
          ),
        ),
      ],
    );

    final visible = Opacity(opacity: dimmed ? 0.35 : 1, child: pin);
    if (!inReach) {
      // Out of reach: visible, but not clickable.
      return IgnorePointer(child: visible);
    }
    return Semantics(
      button: true,
      label: 'Open ${tree.title}',
      child: GestureDetector(onTap: onTap, child: visible),
    );
  }
}

class _UserDot extends StatelessWidget {
  const _UserDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: RatschColors.forest.withValues(alpha: 0.14),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: RatschColors.forestDark,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4)],
        ),
      ),
    );
  }
}

class _MapLabel extends StatelessWidget {
  const _MapLabel(this.text, {this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: RatschColors.forest),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: RatschColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// Overlay on the map: the city boundary and, zoomed out, tree dots.
class _GroundPainter extends CustomPainter {
  _GroundPainter({required this.camera, required this.dots});

  final _Camera camera;
  final List<(Offset, Color)> dots;

  @override
  void paint(Canvas canvas, Size size) {
    // Munich's city limits.
    final city = Path();
    for (var i = 0; i < munichOutline.length; i++) {
      final s = camera.latLon(munichOutline[i].lat, munichOutline[i].lon);
      i == 0 ? city.moveTo(s.dx, s.dy) : city.lineTo(s.dx, s.dy);
    }
    city.close();
    canvas.drawPath(
      city,
      Paint()
        ..color = RatschColors.forestDark.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );

    // Zoomed-out tree dots.
    final p = Paint();
    final ring = Paint()..color = Colors.white;
    final r = (3.2 - camera.mpp / 15).clamp(1.6, 3.2);
    for (final (o, color) in dots) {
      canvas.drawCircle(o, r + 0.8, ring);
      p.color = color;
      canvas.drawCircle(o, r, p);
    }
  }

  @override
  bool shouldRepaint(covariant _GroundPainter old) => true;
}
