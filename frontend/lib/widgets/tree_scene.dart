import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../data/weather.dart';

/// Puts [child] (the 3D tree) into a little animated landscape: a sky that
/// matches the current weather at ([lat], [lon]), a meadow behind the tree,
/// grass blades in front of it, and rain / snow / fog / lightning on top.
///
/// Tap the weather chip to preview other weather (demo), long-press it to
/// toggle day/night; the tap after the last kind returns to the live weather.
class TreeScene extends StatefulWidget {
  const TreeScene({
    super.key,
    required this.lat,
    required this.lon,
    required this.child,
  });

  final double lat;
  final double lon;
  final Widget child;

  @override
  State<TreeScene> createState() => _TreeSceneState();
}

class _TreeSceneState extends State<TreeScene>
    with SingleTickerProviderStateMixin {
  static const _fallback = Weather(
    kind: WeatherKind.clear,
    intensity: 0,
    isDay: true,
    temperatureC: 0,
    windKmh: 8,
  );

  late final Ticker _ticker;
  final _time = ValueNotifier<double>(0);
  final _scene = _SceneSeeds(42);

  Weather? _live;
  bool _failed = false;

  /// Demo override: index into [WeatherKind.values], or null for live.
  int? _demoKind;
  bool? _demoDay;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) => _time.value = d.inMicroseconds / 1e6)
      ..start();
    WeatherService.current(widget.lat, widget.lon).then(
      (w) {
        if (mounted) setState(() => _live = w);
      },
      onError: (Object _) {
        if (mounted) setState(() => _failed = true);
      },
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  Weather get _weather {
    var w = _live ?? _fallback;
    if (_demoKind != null) {
      final kind = WeatherKind.values[_demoKind!];
      w = w.copyWith(kind: kind, intensity: kind == WeatherKind.drizzle ? 0.5 : 0.8);
    }
    if (_demoDay != null) w = w.copyWith(isDay: _demoDay);
    return w;
  }

  void _cycleWeather() => setState(() {
    final next = (_demoKind ?? -1) + 1;
    _demoKind = next >= WeatherKind.values.length ? null : next;
  });

  void _toggleDay() => setState(() => _demoDay = !_weather.isDay);

  @override
  Widget build(BuildContext context) {
    final w = _weather;
    final demo = _demoKind != null || _demoDay != null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(
            painter: _BackPainter(w, _scene, _time),
            isComplex: true,
          ),
          widget.child,
          IgnorePointer(
            child: CustomPaint(painter: _FrontPainter(w, _scene, _time)),
          ),
          Positioned(
            left: 10,
            top: 10,
            child: _WeatherChip(
              weather: w,
              loading: _live == null && !_failed,
              unavailable: _failed && !demo,
              demo: demo,
              onTap: _cycleWeather,
              onLongPress: _toggleDay,
            ),
          ),
          if (_live != null)
            const Positioned(
              right: 10,
              bottom: 6,
              child: IgnorePointer(
                child: Text(
                  'Weather: Open-Meteo',
                  style: TextStyle(fontSize: 9, color: Colors.white70),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WeatherChip extends StatelessWidget {
  const _WeatherChip({
    required this.weather,
    required this.loading,
    required this.unavailable,
    required this.demo,
    required this.onTap,
    required this.onLongPress,
  });

  final Weather weather;
  final bool loading;
  final bool unavailable;
  final bool demo;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  IconData get _icon => switch (weather.kind) {
    WeatherKind.clear =>
      weather.isDay ? Icons.wb_sunny_rounded : Icons.nightlight_round,
    WeatherKind.partlyCloudy => Icons.wb_cloudy_outlined,
    WeatherKind.cloudy => Icons.cloud_rounded,
    WeatherKind.fog => Icons.foggy,
    WeatherKind.drizzle => Icons.grain,
    WeatherKind.rain => Icons.water_drop_rounded,
    WeatherKind.snow => Icons.ac_unit_rounded,
    WeatherKind.thunder => Icons.thunderstorm_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final String text;
    if (loading) {
      text = 'Checking the sky…';
    } else if (unavailable) {
      text = 'Weather unavailable';
    } else if (demo) {
      text = '${weather.label} · preview';
    } else {
      text = '${weather.temperatureC.round()}° · ${weather.label}';
    }
    return Tooltip(
      message: 'Tap to preview other weather, hold for day/night',
      child: Material(
        color: Colors.white.withValues(alpha: 0.85),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_icon, size: 15, color: const Color(0xFF2E4A5C)),
                const SizedBox(width: 5),
                Text(
                  text,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1C2A1F),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Scene layout + random seeds (fixed per widget, so nothing jumps on rebuild)
// ---------------------------------------------------------------------------

/// Horizon height and the centre of the lawn the tree stands on, as
/// fractions of the scene height. `<model-viewer>` frames the whole tree, so
/// its trunk base ends up near the bottom of the view.
const _horizon = 0.62;
const _lawnY = 0.86;

class _Blade {
  _Blade(math.Random r, {required this.front})
    : x = r.nextDouble(),
      height = front ? 0.05 + r.nextDouble() * 0.09 : 0.015 + r.nextDouble() * 0.03,
      width = front ? 2.5 + r.nextDouble() * 3 : 1.2 + r.nextDouble() * 1.4,
      shade = r.nextDouble(),
      phase = r.nextDouble() * math.pi * 2,
      lean = (r.nextDouble() - 0.5) * 0.6,
      depth = r.nextDouble();

  final bool front;
  final double x, height, width, shade, phase, lean, depth;
}

class _Particle {
  _Particle(math.Random r)
    : x = r.nextDouble(),
      y = r.nextDouble(),
      speed = 0.75 + r.nextDouble() * 0.5,
      size = r.nextDouble(),
      phase = r.nextDouble() * math.pi * 2;

  final double x, y, speed, size, phase;
}

class _Cloud {
  _Cloud(math.Random r)
    : x = r.nextDouble(),
      y = 0.04 + r.nextDouble() * 0.26,
      scale = 0.7 + r.nextDouble() * 0.6,
      speed = 0.006 + r.nextDouble() * 0.01;

  final double x, y, scale, speed;
}

class _SceneSeeds {
  _SceneSeeds(int seed) {
    final r = math.Random(seed);
    backBlades = List.generate(260, (_) => _Blade(r, front: false));
    frontBlades = List.generate(90, (_) => _Blade(r, front: true))
      ..sort((a, b) => a.depth.compareTo(b.depth));
    particles = List.generate(220, (_) => _Particle(r));
    clouds = List.generate(6, (_) => _Cloud(r));
    stars = List.generate(40, (_) => _Particle(r));
    flowers = List.generate(18, (_) => _Particle(r));
  }

  late final List<_Blade> backBlades;
  late final List<_Blade> frontBlades;
  late final List<_Particle> particles;
  late final List<_Cloud> clouds;
  late final List<_Particle> stars;
  late final List<_Particle> flowers;
}

// ---------------------------------------------------------------------------
// Colours
// ---------------------------------------------------------------------------

bool _snowy(Weather w) => w.kind == WeatherKind.snow;

(Color, Color) _skyColors(Weather w) {
  final (top, bottom) = switch (w.kind) {
    WeatherKind.clear => (const Color(0xFF5FAEE6), const Color(0xFFD3ECF7)),
    WeatherKind.partlyCloudy => (const Color(0xFF7DB6DF), const Color(0xFFDCEBF2)),
    WeatherKind.cloudy => (const Color(0xFF97A5B1), const Color(0xFFD6DBDF)),
    WeatherKind.fog => (const Color(0xFFBFC6CA), const Color(0xFFE6E8E6)),
    WeatherKind.drizzle => (const Color(0xFF7F8E9B), const Color(0xFFC2CBD0)),
    WeatherKind.rain => (const Color(0xFF65737F), const Color(0xFFAEB7BD)),
    WeatherKind.snow => (const Color(0xFFA9B5C1), const Color(0xFFE9EDF1)),
    WeatherKind.thunder => (const Color(0xFF3A414C), const Color(0xFF79828B)),
  };
  if (w.isDay) return (top, bottom);
  const nightTop = Color(0xFF0B1528);
  const nightBottom = Color(0xFF26364F);
  return (Color.lerp(top, nightTop, 0.8)!, Color.lerp(bottom, nightBottom, 0.75)!);
}

Color _night(Weather w, Color c, [double amount = 0.55]) =>
    w.isDay ? c : Color.lerp(c, const Color(0xFF0B1528), amount)!;

/// Grass colour for shade 0..1 (dark → light), dulled under grey skies.
Color _grass(Weather w, double shade) {
  var c = Color.lerp(const Color(0xFF2F5E25), const Color(0xFF86B94E), shade)!;
  if (w.kind != WeatherKind.clear && w.kind != WeatherKind.partlyCloudy) {
    c = Color.lerp(c, const Color(0xFF4F5F45), 0.25)!;
  }
  return _night(w, c);
}

// ---------------------------------------------------------------------------
// Behind the tree: sky, sun/moon, stars, clouds, meadow
// ---------------------------------------------------------------------------

class _BackPainter extends CustomPainter {
  _BackPainter(this.w, this.s, this.time) : super(repaint: time);

  final Weather w;
  final _SceneSeeds s;
  final ValueNotifier<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final W = size.width, H = size.height;
    final (top, bottom) = _skyColors(w);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ).createShader(Rect.fromLTWH(0, 0, W, H * _horizon)),
    );

    final clearish =
        w.kind == WeatherKind.clear || w.kind == WeatherKind.partlyCloudy;
    if (!w.isDay && clearish) _stars(canvas, W, H, t);
    if (clearish) w.isDay ? _sun(canvas, W, H, t) : _moon(canvas, W, H, top);
    _clouds(canvas, W, H, t);
    _meadow(canvas, W, H, t);
  }

  void _stars(Canvas canvas, double W, double H, double t) {
    final p = Paint();
    for (final st in s.stars) {
      final tw = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(t * 2 + st.phase));
      p.color = Colors.white.withValues(alpha: 0.8 * tw);
      canvas.drawCircle(
        Offset(st.x * W, st.y * H * (_horizon - 0.05)),
        0.6 + st.size * 1.0,
        p,
      );
    }
  }

  void _sun(Canvas canvas, double W, double H, double t) {
    final c = Offset(W * 0.82, H * 0.16);
    const r = 17.0;
    canvas.drawCircle(
      c,
      r * 3.2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFFF3B0).withValues(alpha: 0.75),
            const Color(0xFFFFF3B0).withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r * 3.2)),
    );
    final ray = Paint()
      ..color = const Color(0xFFFFD75E).withValues(alpha: 0.8)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 12; i++) {
      final a = t * 0.25 + i * math.pi / 6;
      final pulse = 1 + 0.12 * math.sin(t * 2 + i);
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + d * (r + 5), c + d * (r + 5 + 9 * pulse), ray);
    }
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFFFFD34D));
  }

  void _moon(Canvas canvas, double W, double H, Color sky) {
    final c = Offset(W * 0.82, H * 0.16);
    const r = 14.0;
    canvas.drawCircle(
      c,
      r * 2.6,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.25),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r * 2.6)),
    );
    final moon = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: c, radius: r)),
      Path()..addOval(Rect.fromCircle(center: c + const Offset(7, -4), radius: r)),
    );
    canvas.drawPath(moon, Paint()..color = const Color(0xFFF3EFD8));
  }

  void _clouds(Canvas canvas, double W, double H, double t) {
    final (count, color) = switch (w.kind) {
      WeatherKind.clear => (0, Colors.white),
      WeatherKind.partlyCloudy => (3, Colors.white),
      WeatherKind.cloudy => (6, const Color(0xFFE9ECEF)),
      WeatherKind.fog => (4, const Color(0xFFEEEFEE)),
      WeatherKind.drizzle => (5, const Color(0xFFC9D0D5)),
      WeatherKind.rain => (6, const Color(0xFFA7B0B7)),
      WeatherKind.snow => (5, const Color(0xFFE4E8EC)),
      WeatherKind.thunder => (6, const Color(0xFF5E6670)),
    };
    final windFactor = 1 + w.windKmh / 15;
    final paint = Paint()..color = _night(w, color, 0.65).withValues(alpha: 0.92);
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: w.isDay ? 0.06 : 0.12);
    for (final cl in s.clouds.take(count)) {
      final x = ((cl.x + t * cl.speed * windFactor) % 1.5 - 0.25) * W;
      final y = cl.y * H;
      final k = cl.scale * (W / 360).clamp(0.7, 1.6);
      const puffs = [
        (-26.0, 6.0, 15.0),
        (0.0, -4.0, 21.0),
        (24.0, 4.0, 16.0),
        (8.0, 12.0, 14.0),
        (-10.0, 12.0, 13.0),
      ];
      for (final (dx, dy, r) in puffs) {
        canvas.drawCircle(Offset(x + dx * k, y + dy * k + 4 * k), r * k, shadow);
      }
      for (final (dx, dy, r) in puffs) {
        canvas.drawCircle(Offset(x + dx * k, y + dy * k), r * k, paint);
      }
    }
  }

  void _meadow(Canvas canvas, double W, double H, double t) {
    final snowy = _snowy(w);
    final hy = H * _horizon;

    // Distant tree line on the horizon.
    final far = Paint()
      ..color = _night(
        w,
        snowy ? const Color(0xFFB9C6C9) : const Color(0xFF6C8F67),
        0.6,
      ).withValues(alpha: w.kind == WeatherKind.fog ? 0.35 : 0.9);
    final hills = Path()..moveTo(0, hy);
    for (var i = 0; i <= 24; i++) {
      final x = W * i / 24;
      final bump = 6 + 5 * math.sin(i * 1.7) + 4 * math.sin(i * 0.6 + 1);
      hills.lineTo(x, hy - bump);
    }
    hills
      ..lineTo(W, hy + 4)
      ..lineTo(0, hy + 4)
      ..close();
    canvas.drawPath(hills, far);

    // Ground.
    final groundTop = snowy ? const Color(0xFFE6ECF1) : _grass(w, 0.75);
    final groundBottom = snowy ? const Color(0xFFCAD5DE) : _grass(w, 0.25);
    canvas.drawRect(
      Rect.fromLTRB(0, hy, W, H),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_night(w, groundTop), _night(w, groundBottom)],
        ).createShader(Rect.fromLTRB(0, hy, W, H)),
    );

    // Lighter lawn the tree stands on, with a soft contact shadow.
    final lawn = Rect.fromCenter(
      center: Offset(W / 2, H * _lawnY),
      width: W * 0.95,
      height: H * 0.2,
    );
    canvas.drawOval(
      lawn,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _night(w, snowy ? Colors.white : _grass(w, 0.95)).withValues(alpha: 0.7),
            _night(w, snowy ? Colors.white : _grass(w, 0.95)).withValues(alpha: 0),
          ],
        ).createShader(lawn),
    );

    // Puddles while it rains.
    if (w.kind == WeatherKind.rain || w.kind == WeatherKind.thunder) {
      final puddle = Paint()
        ..color = _night(w, const Color(0xFF9FB4C3)).withValues(alpha: 0.55);
      for (final (px, py, pw) in const [(0.2, 0.8, 0.16), (0.74, 0.9, 0.2), (0.55, 0.72, 0.1)]) {
        final rect = Rect.fromCenter(
          center: Offset(W * px, H * py),
          width: W * pw,
          height: H * pw * 0.22,
        );
        canvas.drawOval(rect, puddle);
        // Ripples.
        final ph = (t * 1.3 + px * 7) % 1;
        canvas.drawOval(
          Rect.fromCenter(
            center: rect.center,
            width: rect.width * 0.8 * ph,
            height: rect.height * 0.8 * ph,
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = Colors.white.withValues(alpha: 0.5 * (1 - ph)),
        );
      }
    }

    // Short blades scattered over the meadow (perspective: smaller far away).
    final wind = 1 + w.windKmh / 20;
    final blade = Paint();
    for (final b in s.backBlades) {
      final y = hy + 4 + math.pow(b.depth, 1.6) * (H - hy - 4);
      final persp = 0.4 + 0.9 * (y - hy) / (H - hy);
      final h = b.height * H * persp * (snowy ? 0.5 : 1);
      final sway = math.sin(t * 1.6 + b.phase + b.x * 4) * 2.5 * wind * persp;
      blade.color = snowy
          ? _night(w, Color.lerp(const Color(0xFF6E8F5A), Colors.white, 0.45)!)
          : _grass(w, b.shade);
      _drawBlade(canvas, blade, b.x * W, y, h, b.width * persp, b.lean * h + sway);
    }

    // A few flowers on sunny days.
    if (!snowy && w.kind != WeatherKind.thunder) {
      final flower = Paint();
      for (final f in s.flowers) {
        final y = hy + 10 + f.y * (H - hy - 14);
        final r = 1.2 + 2 * (y - hy) / (H - hy);
        flower.color = _night(
          w,
          [const Color(0xFFFFF7E0), const Color(0xFFF2C14E), const Color(0xFFE8A0BF)][(f.size * 3).floor() % 3],
        );
        canvas.drawCircle(Offset(f.x * W, y), r, flower);
      }
    }
  }

  @override
  bool shouldRepaint(_BackPainter old) => old.w != w;
}

void _drawBlade(
  Canvas canvas,
  Paint paint,
  double x,
  double baseY,
  double h,
  double width,
  double tipDx,
) {
  final path = Path()
    ..moveTo(x - width / 2, baseY)
    ..quadraticBezierTo(x - width / 4 + tipDx * 0.3, baseY - h * 0.6, x + tipDx, baseY - h)
    ..quadraticBezierTo(x + width / 4 + tipDx * 0.3, baseY - h * 0.6, x + width / 2, baseY)
    ..close();
  canvas.drawPath(path, paint);
}

// ---------------------------------------------------------------------------
// In front of the tree: grass, precipitation, fog, lightning
// ---------------------------------------------------------------------------

class _FrontPainter extends CustomPainter {
  _FrontPainter(this.w, this.s, this.time) : super(repaint: time);

  final Weather w;
  final _SceneSeeds s;
  final ValueNotifier<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final W = size.width, H = size.height;
    _grassFront(canvas, W, H, t);
    switch (w.kind) {
      case WeatherKind.rain || WeatherKind.thunder:
        _rain(canvas, W, H, t, length: 16, speed: 1.6, alpha: 0.55);
      case WeatherKind.drizzle:
        _rain(canvas, W, H, t, length: 7, speed: 1.1, alpha: 0.45);
      case WeatherKind.snow:
        _snow(canvas, W, H, t);
      case WeatherKind.fog:
        _fog(canvas, W, H, t);
      default:
        break;
    }
    if (w.kind == WeatherKind.thunder) _lightning(canvas, W, H, t);
  }

  void _grassFront(Canvas canvas, double W, double H, double t) {
    final snowy = _snowy(w);
    final wind = 1 + w.windKmh / 20;
    final paint = Paint();
    for (final b in s.frontBlades) {
      final y = H + 2 - b.depth * H * 0.03;
      final h = b.height * H * (snowy ? 0.6 : 1);
      final sway = math.sin(t * 1.3 + b.phase + b.x * 3) * 5 * wind;
      paint.color = _grass(w, 0.15 + b.shade * 0.6 + b.depth * 0.2);
      _drawBlade(canvas, paint, b.x * W, y, h, b.width, b.lean * h + sway);
      if (snowy) {
        // Snow caps on the tips.
        canvas.drawCircle(
          Offset(b.x * W + b.lean * h + sway, y - h + 1.5),
          b.width * 0.55,
          Paint()..color = _night(w, Colors.white),
        );
      }
    }
    if (snowy) {
      // Snow drift along the bottom edge.
      final drift = Path()..moveTo(0, H);
      for (var i = 0; i <= 16; i++) {
        final x = W * i / 16;
        drift.lineTo(x, H - 6 - 4 * math.sin(i * 1.3) - 3 * math.sin(i * 0.5));
      }
      drift
        ..lineTo(W, H)
        ..close();
      canvas.drawPath(drift, Paint()..color = _night(w, const Color(0xFFF4F7FA)));
    }
  }

  void _rain(
    Canvas canvas,
    double W,
    double H,
    double t, {
    required double length,
    required double speed,
    required double alpha,
  }) {
    final n = (s.particles.length * (0.25 + 0.75 * w.intensity)).round();
    final slant = (w.windKmh / 30).clamp(0.05, 0.6);
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: w.isDay ? alpha : alpha * 0.7)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (final p in s.particles.take(n)) {
      final y = ((p.y + t * speed * p.speed) % 1.15 - 0.1) * H;
      final x = (p.x * 1.3 - 0.15) * W + slant * y;
      final l = length * (0.7 + p.size * 0.6);
      canvas.drawLine(Offset(x, y), Offset(x + slant * l, y + l), paint);
    }
  }

  void _snow(Canvas canvas, double W, double H, double t) {
    final n = (s.particles.length * (0.3 + 0.7 * w.intensity)).round();
    final drift = w.windKmh / 60;
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.9);
    for (final p in s.particles.take(n)) {
      final fall = t * 0.09 * p.speed;
      final y = ((p.y + fall) % 1.1 - 0.05) * H;
      final x =
          ((p.x + fall * drift) % 1) * W + math.sin(t * 1.1 + p.phase) * 8 * (0.5 + p.size);
      canvas.drawCircle(Offset(x, y), 1.2 + p.size * 2.3, paint);
    }
  }

  void _fog(Canvas canvas, double W, double H, double t) {
    final paint = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    for (var i = 0; i < 4; i++) {
      final y = H * (0.35 + i * 0.17);
      final dx = math.sin(t * 0.15 + i * 1.7) * W * 0.15;
      paint.color = _night(w, Colors.white, 0.5)
          .withValues(alpha: 0.22 + 0.2 * w.intensity * (i.isEven ? 1 : 0.7));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(W / 2 + dx, y), width: W * 1.4, height: H * 0.12),
          const Radius.circular(40),
        ),
        paint,
      );
    }
  }

  void _lightning(Canvas canvas, double W, double H, double t) {
    // Two quick flashes every ~6.5 s.
    final ph = t % 6.5;
    final flash = ph < 0.09
        ? 0.55
        : (ph > 0.18 && ph < 0.3)
        ? 0.35
        : 0.0;
    if (flash == 0) return;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, W, H),
      Paint()..color = Colors.white.withValues(alpha: flash),
    );
    // The bolt itself, in a different spot each time.
    final r = math.Random((t / 6.5).floor());
    var p = Offset(W * (0.15 + r.nextDouble() * 0.7), 0);
    final bolt = Path()..moveTo(p.dx, p.dy);
    while (p.dy < H * _horizon) {
      p += Offset((r.nextDouble() - 0.5) * 26, 10 + r.nextDouble() * 16);
      bolt.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      bolt,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = const Color(0xFFFFF8D6).withValues(alpha: flash * 1.6),
    );
  }

  @override
  bool shouldRepaint(_FrontPainter old) => old.w != w;
}
