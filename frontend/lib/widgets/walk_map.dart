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

  /// Zoom that fits the city of Munich (less if the view would reach past
  /// the map data).
  static const cityMpp = 70.0;

  /// Zoomed out, trees are small dots on the ground. Zooming in past
  /// [pinFadeMpp] they grow out of the ground one by one (as pins, or little
  /// trees on the tilted map) until all of them stand at [pinMaxMpp].
  static const pinFadeMpp = 9.0;
  static const pinMaxMpp = 6.0;

  Offset _center;
  double _mpp;

  Offset get center => _center;
  double get metersPerPixel => _mpp;

  /// What the map shows around [center], in screen pixels at 1 m/px (set
  /// by the map: its size, and how far it reaches into the distance when
  /// tilted). Keeps the view inside the map data.
  Rect? _view;

  void _set(Offset center, double mpp) {
    final (c, m) = _fit(center, mpp);
    _center = c;
    _mpp = m;
    notifyListeners();
  }

  /// [center] and [mpp] limited so the whole view stays on the map data
  /// ([WorldProjection.regionBounds]): no zooming out or panning past it.
  (Offset, double) _fit(Offset center, double mpp) {
    final b = WorldProjection.regionBounds;
    final v = _view;
    if (v == null) {
      return (
        Offset(
          center.dx.clamp(b.left, b.right),
          center.dy.clamp(b.top, b.bottom),
        ),
        mpp.clamp(minMpp, maxMpp),
      );
    }
    final most = math.min(
      maxMpp,
      math.min(b.width / v.width, b.height / v.height),
    );
    final m = mpp.clamp(minMpp, math.max(minMpp, most)).toDouble();
    double within(double x, double lo, double hi) =>
        lo <= hi ? x.clamp(lo, hi) : (lo + hi) / 2;
    return (
      Offset(
        within(center.dx, b.left - v.left * m, b.right - v.right * m),
        within(center.dy, b.top - v.top * m, b.bottom - v.bottom * m),
      ),
      m,
    );
  }

  /// The map's size or tilt changed: remember its view and move back onto
  /// the map data if needed (after this frame, as it's called while
  /// building).
  void _viewChanged(Rect view) {
    if (view == _view) return;
    _view = view;
    final (c, m) = _fit(_center, _mpp);
    if (c != _center || m != _mpp) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _set(_center, _mpp));
    }
  }

  void jumpTo(LatLon p, {double? metersPerPixel}) =>
      _set(WorldProjection.toMeters(p.lat, p.lon), metersPerPixel ?? _mpp);

  void showWholeCity() => _set(WorldProjection.munichBounds.center, cityMpp);

  /// Zoom by [factor] (>1 = closer) around the screen centre.
  void zoomBy(double factor) => _set(_center, _mpp / factor);

  /// Tilted 3D view (the ground leans back, trees stand on it) or flat,
  /// straight from above.
  bool get tilted => _tilted;
  bool _tilted = true;
  set tilted(bool value) {
    if (value == _tilted) return;
    _tilted = value;
    notifyListeners();
  }
}

/// From world metres to the screen. The ground is first laid out flat
/// ("flat" coordinates: the plain top-down map, [center] in the middle), then
/// tilted back by [tilt] around the screen's middle and seen in perspective:
/// the far (upper) part shrinks, the near part grows.
class _Camera {
  _Camera(this.center, this.mpp, this.size, [this.tilt = 0])
    : _cos = math.cos(tilt),
      _sin = math.sin(tilt),
      _eye = math.max(size.height, 1) * 1.5;

  final Offset center;
  final double mpp;
  final Size size;

  /// Radians the ground leans back (0 = straight from above).
  final double tilt;
  final double _cos, _sin;

  /// Distance of the eye from the screen, in pixels (sets the perspective).
  final double _eye;

  Offset get _pivot => size.center(Offset.zero);

  /// World metres → flat map pixels.
  Offset flat(Offset m) => (m - center) / mpp + _pivot;

  /// Flat map pixels → world metres.
  Offset flatToWorld(Offset f) => (f - _pivot) * mpp + center;

  /// How much bigger than on the flat map things look at flat point [f]
  /// (<1 far away, >1 close).
  double depth(Offset f) => _eye / (_eye - (f.dy - _pivot.dy) * _sin);

  Offset project(Offset f) {
    final d = f - _pivot;
    final k = depth(f);
    return _pivot + Offset(d.dx * k, d.dy * _cos * k);
  }

  Offset unproject(Offset screen) {
    final d = screen - _pivot;
    final y = d.dy * _eye / (_cos * _eye + d.dy * _sin);
    final k = _eye / (_eye - y * _sin);
    return _pivot + Offset(d.dx / k, y);
  }

  Offset toScreen(Offset m) => project(flat(m));
  Offset toWorld(Offset s) => flatToWorld(unproject(s));
  Offset latLon(double lat, double lon) =>
      toScreen(WorldProjection.toMeters(lat, lon));
  Offset flatLatLon(double lat, double lon) =>
      flat(WorldProjection.toMeters(lat, lon));

  /// The centre that puts world point [anchor] under [screen] at [mpp].
  Offset centerFor(Offset anchor, Offset screen, double mpp) =>
      anchor - (unproject(screen) - _pivot) * mpp;

  /// The part of the flat map that ends up on screen.
  Rect get flatRect {
    final corners = [
      for (final c in [
        Offset.zero,
        Offset(size.width, 0),
        Offset(0, size.height),
        Offset(size.width, size.height),
      ])
        unproject(c),
    ];
    return Rect.fromLTRB(
      corners.map((c) => c.dx).reduce(math.min),
      corners.map((c) => c.dy).reduce(math.min),
      corners.map((c) => c.dx).reduce(math.max),
      corners.map((c) => c.dy).reduce(math.max),
    );
  }

  Rect get worldRect {
    final f = flatRect;
    return Rect.fromPoints(flatToWorld(f.topLeft), flatToWorld(f.bottomRight));
  }

  /// Draws flat map pixels where [project] puts them (for the ground).
  Matrix4 get matrix {
    final m = Matrix4.identity()
      ..setEntry(1, 1, _cos)
      ..setEntry(3, 1, -_sin / _eye);
    return Matrix4.translationValues(_pivot.dx, _pivot.dy, 0) *
        m *
        Matrix4.translationValues(-_pivot.dx, -_pivot.dy, 0);
  }
}

/// Walkable street-level map of Munich in the Ratsch-Baum park style.
///
/// * Drag / pinch / mouse wheel / double-tap to move around (limited to the Munich area).
/// * Tilted ([WalkMapController.tilted]): the ground leans back in
///   perspective and the trees near you stand on it as little 3D trees.
/// * Tap a tree to open it; within [RatschStore.reachM] of you it says
///   "tap to open" (there you can also hang, take and read).
/// * Your position follows the phone GPS. For debugging, long-press the map
///   to teleport there (until `RatschStore.resumeGps`).
class WalkMap extends StatefulWidget {
  const WalkMap({
    super.key,
    required this.controller,
    required this.onOpenTree,
    this.filter,
    this.reveal,
    this.demoWalk = true,
    this.onUserMove,
  });

  final WalkMapController controller;
  final ValueChanged<RatschTree> onOpenTree;
  final TreeFilter? filter;

  /// 0…1: share of trees shown, nearest first (map "activation" animation).
  final Animation<double>? reveal;

  /// Debug: hold the map for [demoHoldDuration] to teleport there. This also
  /// overrides a live GPS fix until `RatschStore.resumeGps`.
  final bool demoWalk;

  /// The user moved or zoomed the map by hand (e.g. to stop following them).
  final VoidCallback? onUserMove;

  static const demoHoldDuration = Duration(seconds: 1);

  @override
  State<WalkMap> createState() => _WalkMapState();
}

class _WalkMapState extends State<WalkMap> with SingleTickerProviderStateMixin {
  /// How far the ground leans back when tilted.
  static const _tiltAngle = 40 * math.pi / 180;

  /// 0 = flat … 1 = tilted, animated when switching.
  late final AnimationController _tilt = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    value: widget.controller.tilted ? 1 : 0,
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_tiltChanged);
  }

  @override
  void didUpdateWidget(WalkMap old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_tiltChanged);
      widget.controller.addListener(_tiltChanged);
      _tiltChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_tiltChanged);
    _tilt.dispose();
    super.dispose();
  }

  void _tiltChanged() {
    final target = _ctl.tilted ? 1.0 : 0.0;
    if (_tilt.value != target && !_tilt.isAnimating ||
        _tilt.isAnimating && (_tilt.velocity > 0) != _ctl.tilted) {
      _tilt.animateTo(target, curve: Curves.easeInOut);
    }
  }

  _Camera _camera([Offset? center, double? mpp]) => _Camera(
    center ?? _ctl.center,
    mpp ?? _ctl.metersPerPixel,
    _size,
    _tilt.value * _tiltAngle,
  );

  // Gesture start state.
  Offset _startCenter = Offset.zero;
  double _startMpp = 1;
  Offset _startFocal = Offset.zero;
  Size _size = Size.zero;

  WalkMapController get _ctl => widget.controller;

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
    widget.onUserMove?.call();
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
    final cam = _camera(_pinchStartCenter, _pinchStartMpp);
    final anchor = cam.toWorld(_pinchStartFocal);
    _ctl._set(cam.centerFor(anchor, focal, mpp), mpp);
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
    if (d.focalPointDelta != Offset.zero || d.scale != 1) {
      widget.onUserMove?.call();
    }
    final mpp = (_startMpp / d.scale).clamp(
      WalkMapController.minMpp,
      WalkMapController.maxMpp,
    );
    // Keep the world point that was under the fingers under the fingers.
    final cam = _camera(_startCenter, _startMpp);
    final anchor = cam.toWorld(_startFocal);
    _ctl._set(cam.centerFor(anchor, d.localFocalPoint, mpp), mpp);
  }

  void _onWheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    widget.onUserMove?.call();
    final cam = _camera();
    final anchor = cam.toWorld(e.localPosition);
    final mpp = (cam.mpp * math.exp(e.scrollDelta.dy / 400)).clamp(
      WalkMapController.minMpp,
      WalkMapController.maxMpp,
    );
    _ctl._set(cam.centerFor(anchor, e.localPosition, mpp), mpp);
  }

  Offset? _doubleTapPos;

  /// Double-tap zooms in 2x around the tapped point.
  void _onDoubleTap() {
    widget.onUserMove?.call();
    final pos = _doubleTapPos ?? _size.center(Offset.zero);
    final cam = _camera();
    final anchor = cam.toWorld(pos);
    final mpp = (cam.mpp / 2).clamp(
      WalkMapController.minMpp,
      WalkMapController.maxMpp,
    );
    _ctl._set(cam.centerFor(anchor, pos, mpp), mpp);
  }

  /// Debug: walks you (smoothly) to where the map was held. The position
  /// wins over GPS until "back to you".
  void _teleport(Offset screenPos) {
    final cam = _camera();
    RatschScope.read(context)
        .walkTo(WorldProjection.toLatLon(cam.toWorld(screenPos)));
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
                          if (!_hadMultiTouch) _teleport(d.localPosition);
                        },
                      ),
              },
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  _ctl,
                  _tilt,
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
    final cam = _camera();
    _ctl._viewChanged(cam.flatRect.shift(-cam._pivot));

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

    final userFlat = cam.flatLatLon(
      store.userLocation.lat,
      store.userLocation.lon,
    );
    final user = cam.project(userFlat);
    final reachPx = math.max(RatschStore.reachM / cam.mpp, 8.0);
    // 0 = all dots … 1 = all trees standing
    final grow =
        ((WalkMapController.pinFadeMpp - cam.mpp) /
                (WalkMapController.pinFadeMpp - WalkMapController.pinMaxMpp))
            .clamp(0.0, 1.0);
    // Each tree grows at its own moment within that, so they come one by one
    double appear(RatschTree t) {
      if (grow >= 1 || store.inReach(t)) return grow > 0 ? 1 : 0;
      final start = (t.id.hashCode % 1000) / 1000 * 0.6;
      return ((grow - start) / 0.4).clamp(0.0, 1.0);
    }

    // Little 3D trees once the ground leans back noticeably
    final standing = _tilt.value > 0.35;
    final onScreen = (Offset.zero & cam.size).inflate(60);

    // Your home tree is drawn on its own, on top, and as a pin even when
    // the others are dots.
    final home = store.adoptedTree;
    final homeFlat = home == null ? null : cam.flatLatLon(home.lat, home.lon);
    final homeAt = homeFlat == null ? null : cam.project(homeFlat);
    final showHome = homeAt != null && onScreen.contains(homeAt);
    final others = [
      for (final t in trees)
        if (t.id != home?.id) t,
    ];

    // Draw the far (north-most) ones first so nearer ones overlap them.
    final sorted = others..sort((a, b) => b.lat.compareTo(a.lat));
    final ground = cam.flatRect.inflate(40);

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        // The ground: drawn flat, then leaned back in perspective.
        Positioned.fill(
          child: IgnorePointer(
            child: Transform(
              transform: cam.matrix,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fromRect(
                    rect: ground,
                    child: CustomPaint(
                      painter: MunichBasemapPainter(
                        worldTopLeft: cam.flatToWorld(ground.topLeft),
                        mpp: cam.mpp,
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _GroundPainter(
                        camera: cam,
                        dots: grow >= 1
                            ? const []
                            : [
                                for (final t in others)
                                  if (appear(t) < 1)
                                    (
                                      cam.flatLatLon(t.lat, t.lon),
                                      widget.filter == null || widget.filter!(t)
                                          ? RatschColors.activity[store
                                                .activityLevel(t)]
                                          : const Color(0x33809070),
                                      1 - appear(t),
                                    ),
                              ],
                      ),
                    ),
                  ),
                  // Reach circle around you, on the ground.
                  Positioned(
                    left: userFlat.dx - reachPx,
                    top: userFlat.dy - reachPx,
                    width: reachPx * 2,
                    height: reachPx * 2,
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
                  // The soft halo under your dot, lying on the ground too.
                  Positioned(
                    left: userFlat.dx - _UserDot.halo / 2,
                    top: userFlat.dy - _UserDot.halo / 2,
                    width: _UserDot.halo,
                    height: _UserDot.halo,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: RatschColors.forest.withValues(alpha: 0.14),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Haze over the distance.
        if (_tilt.value > 0)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: cam.size.height * 0.3,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      RatschColors.mapGround.withValues(
                        alpha: 0.85 * _tilt.value,
                      ),
                      RatschColors.mapGround.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ..._placeLabels(cam),
        if (grow > 0)
          for (final t in sorted)
            if (appear(t) > 0 && onScreen.contains(cam.latLon(t.lat, t.lon)))
              _positionedPin(
                cam.latLon(t.lat, t.lon),
                _MapPin(
                  tree: t,
                  level: store.activityLevel(t),
                  inReach: store.inReach(t),
                  dimmed: widget.filter != null && !widget.filter!(t),
                  showName: cam.mpp < 2.5 && t.story != null,
                  standing: standing,
                  scale: cam.depth(cam.flatLatLon(t.lat, t.lon)),
                  appear: appear(t),
                  onTap: () => widget.onOpenTree(t),
                ),
              ),
        if (home != null && homeAt != null && showHome)
          _positionedPin(
            homeAt,
            _MapPin(
              tree: home,
              level: store.activityLevel(home),
              inReach: store.inReach(home),
              dimmed: false,
              showName: false,
              home: true,
              standing: standing,
              scale: cam.depth(homeFlat!),
              onTap: () => widget.onOpenTree(home),
            ),
          ),
        Positioned(
          left: user.dx - _UserDot.size / 2,
          top: user.dy - _UserDot.size / 2,
          child: const IgnorePointer(child: _UserDot()),
        ),
      ],
    );
  }

  /// Anchors a pin's circle centre (or a standing tree's foot) on [p].
  Widget _positionedPin(Offset p, _MapPin pin) {
    return Positioned(
      key: ValueKey(pin.tree.id),
      left: p.dx - 70,
      top: p.dy - pin.anchorFromTop,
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
    this.home = false,
    this.standing = false,
    this.scale = 1,
    this.appear = 1,
  });

  final RatschTree tree;
  final int level;
  final bool inReach;
  final bool dimmed;
  final bool showName;
  final VoidCallback onTap;

  /// Your adopted tree: a heart badge on its pin.
  final bool home;

  /// A little 3D tree standing on the tilted ground instead of a round pin,
  /// [scale]d by how near it is.
  final bool standing;
  final double scale;

  /// 0…1 while growing out of the ground (zooming in), 1 = fully there.
  final double appear;
  double get _grown => Curves.easeOut.transform(appear);

  /// The home tree's heart badge.
  static const homeColor = Color(0xFFC0504D);

  static const _labelH = 21.0;

  /// Livelier trees ([level]) are drawn a bit bigger.
  static const _levelScale = [0.85, 1.0, 1.12, 1.25];

  double get size =>
      (inReach ? 34 : (home ? 30 : 24)) *
      _levelScale[level] *
      (0.4 + 0.6 * _grown);
  bool get hasLabel => (inReach || showName) && appear >= 1;

  /// A standing tree's height.
  double get treeHeight =>
      (inReach ? 50.0 : (home ? 44.0 : 36.0)) *
      _levelScale[level] *
      scale.clamp(0.45, 1.5) *
      (0.15 + 0.85 * _grown);

  /// Distance from the widget's top to the pin circle's centre, or to the
  /// standing tree's foot.
  double get anchorFromTop =>
      (hasLabel ? _labelH : 0) +
      (standing ? treeHeight * (1 - _StandingTreePainter.foot) : size / 2);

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
                  color: inReach ? RatschColors.forestDark : RatschColors.card,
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
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        Stack(
          clipBehavior: Clip.none,
          children: [
            if (standing)
              SizedBox(
                width: treeHeight * 0.9,
                height: treeHeight,
                child: CustomPaint(
                  painter: _StandingTreePainter(
                    crown: color,
                    lit: level == 3,
                    highlight: inReach,
                  ),
                ),
              )
            else
              _circle(color),
            if (home)
              Positioned(
                right: standing ? treeHeight * 0.05 : -5,
                top: -5,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: homeColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: const Icon(
                    Icons.favorite,
                    size: 9,
                    color: Colors.white,
                  ),
                ),
              ),
          ],
        ),
      ],
    );

    final visible = Opacity(
      opacity: (dimmed ? 0.35 : 1) * appear.clamp(0.0, 1.0),
      child: pin,
    );
    // Not until it has grown in (zooming), so faint ones don't catch taps
    if (appear < 1) return IgnorePointer(child: visible);
    return Semantics(
      button: true,
      label: 'Open ${tree.title}',
      child: GestureDetector(onTap: onTap, child: visible),
    );
  }

  /// The pin's round body: a tree in its activity [color].
  Widget _circle(Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: inReach ? RatschColors.forest : RatschColors.card,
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
    );
  }
}

/// Your position: a dot facing the screen. Its soft [halo] lies on the
/// (tilted) ground, drawn with the reach circle.
class _UserDot extends StatelessWidget {
  const _UserDot();

  static const size = 16.0;
  static const halo = 44.0;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: RatschColors.forestDark,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4)],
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
        color: RatschColors.card.withValues(alpha: 0.92),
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
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: RatschColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// Overlay on the (flat, then tilted) ground: the city boundary and, zoomed
/// out, tree dots, in flat map pixels.
class _GroundPainter extends CustomPainter {
  _GroundPainter({required this.camera, required this.dots});

  final _Camera camera;

  /// Position, colour and opacity (fading out as its tree grows).
  final List<(Offset, Color, double)> dots;

  @override
  void paint(Canvas canvas, Size size) {
    // Munich's city limits.
    final city = Path();
    for (var i = 0; i < munichOutline.length; i++) {
      final s = camera.flatLatLon(munichOutline[i].lat, munichOutline[i].lon);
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
    final ring = Paint();
    final r = (3.2 - camera.mpp / 15).clamp(1.6, 3.2);
    for (final (o, color, opacity) in dots) {
      ring.color = Colors.white.withValues(alpha: opacity);
      canvas.drawCircle(o, r + 0.8, ring);
      p.color = color.withValues(alpha: color.a * opacity);
      canvas.drawCircle(o, r, p);
    }
  }

  @override
  bool shouldRepaint(covariant _GroundPainter old) => true;
}

/// A little low-poly tree standing on the tilted map: a shadow on the
/// ground, a trunk and a faceted crown in the tree's activity colour (lit
/// up in gold, outlined in white when you can open it).
class _StandingTreePainter extends CustomPainter {
  _StandingTreePainter({
    required this.crown,
    required this.lit,
    required this.highlight,
  });

  final Color crown;
  final bool lit;
  final bool highlight;

  /// Where the foot is, as a share of the height from the bottom.
  static const foot = 0.08;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final footY = h * (1 - foot);
    final cx = w / 2;

    // Shadow on the ground, falling a little to the right
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx + w * 0.08, footY),
        width: w * 0.8,
        height: h * 0.14,
      ),
      Paint()..color = const Color(0x33000000),
    );
    // Trunk
    final trunk = Path()
      ..moveTo(cx - w * 0.07, footY)
      ..lineTo(cx - w * 0.045, h * 0.5)
      ..lineTo(cx + w * 0.045, h * 0.5)
      ..lineTo(cx + w * 0.07, footY)
      ..close();
    canvas.drawPath(trunk, Paint()..color = const Color(0xFF7A5232));

    // Crown: a faceted gem, lighter on the sunny left
    final c = Offset(cx, h * 0.36);
    final rx = w * 0.46, ry = h * 0.34;
    final rim = [
      for (var i = 0; i < 7; i++)
        c +
            Offset(
              rx * math.cos(-math.pi / 2 + i * (2 * math.pi) / 7),
              ry * math.sin(-math.pi / 2 + i * (2 * math.pi) / 7),
            ),
    ];
    if (lit) {
      canvas.drawCircle(
        c,
        rx * 1.15,
        Paint()
          ..color = RatschColors.gold.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    final hub = c + Offset(-rx * 0.15, -ry * 0.15);
    final hsl = HSLColor.fromColor(crown);
    for (var i = 0; i < rim.length; i++) {
      final a = rim[i], b = rim[(i + 1) % rim.length];
      // Faces towards the upper left catch the light
      final mid = (a + b) / 2 - c;
      final light = (-mid.dx / rx - mid.dy / ry) * 0.5;
      final face = hsl
          .withLightness((hsl.lightness + light * 0.16).clamp(0.08, 0.92))
          .toColor();
      canvas.drawPath(
        Path()
          ..moveTo(hub.dx, hub.dy)
          ..lineTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..close(),
        Paint()..color = face,
      );
    }
    if (highlight) {
      canvas.drawPath(
        Path()..addPolygon(rim, true),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
    }
    if (lit) {
      // A few golden sparkles around the crown
      final sparkle = Paint()..color = RatschColors.gold;
      for (final (dx, dy, k) in const [
        (-0.95, -0.55, 0.16),
        (0.9, -0.85, 0.12),
        (1.0, 0.25, 0.1),
      ]) {
        _star(canvas, c + Offset(dx * rx, dy * ry), rx * k, sparkle);
      }
    }
  }

  /// A four-pointed star of radius [r] at [p].
  static void _star(Canvas canvas, Offset p, double r, Paint paint) {
    final w = r * 0.28;
    canvas.drawPath(
      Path()
        ..moveTo(p.dx, p.dy - r)
        ..lineTo(p.dx + w, p.dy - w)
        ..lineTo(p.dx + r, p.dy)
        ..lineTo(p.dx + w, p.dy + w)
        ..lineTo(p.dx, p.dy + r)
        ..lineTo(p.dx - w, p.dy + w)
        ..lineTo(p.dx - r, p.dy)
        ..lineTo(p.dx - w, p.dy - w)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_StandingTreePainter old) =>
      old.crown != crown || old.lit != lit || old.highlight != highlight;
}
