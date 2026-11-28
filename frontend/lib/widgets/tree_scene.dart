import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../data/weather.dart';

/// Stands [child] (the 3D tree) on a small round patch of grass and floats
/// the current weather at ([lat], [lon]) above it: sun or moon, clouds, rain,
/// snow, fog, lightning. Everything else stays transparent.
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
  final _seeds = _SceneSeeds(42);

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
      w = w.copyWith(
        kind: kind,
        intensity: kind == WeatherKind.drizzle ? 0.5 : 0.8,
      );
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
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: CustomPaint(painter: _BackPainter(w, _seeds, _time)),
          ),
          widget.child,
          IgnorePointer(
            child: CustomPaint(painter: _FrontPainter(w, _seeds, _time)),
          ),
          Positioned(
            left: 10,
            top: 6,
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
              bottom: 2,
              child: IgnorePointer(
                child: Text(
                  'Weather: Open-Meteo',
                  style: TextStyle(fontSize: 9, color: Color(0xFF6E7869)),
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
// Layout + random seeds (fixed per widget, so nothing jumps on rebuild)
// ---------------------------------------------------------------------------

/// The grass patch: an ellipse whose centre sits where `<model-viewer>`
/// usually puts the trunk base, near the bottom of the view.
class _Patch {
  _Patch(Size size)
    : center = Offset(size.width / 2, size.height * 0.87),
      rx = math.min(size.width * 0.36, 150),
      ry = math.min(size.width * 0.36, 150) * 0.24,
      thickness = math.min(size.width * 0.36, 150) * 0.1;

  final Offset center;
  final double rx, ry, thickness;

  Rect get top =>
      Rect.fromCenter(center: center, width: rx * 2, height: ry * 2);

  /// Point on the top surface for polar coordinates r 0..1, a radians.
  Offset at(double r, double a) =>
      center + Offset(math.cos(a) * rx * r, math.sin(a) * ry * r);

  /// Where the weather starts (below the clouds) and how wide it falls.
  double get skyY => center.dy - ry - 200;
  double get left => center.dx - rx * 1.1;
  double get width => rx * 2.2;
}

class _Blade {
  _Blade(math.Random r)
    : radius = math.sqrt(r.nextDouble()) * 0.95,
      angle = r.nextDouble() * math.pi * 2,
      height = 5 + r.nextDouble() * 9,
      width = 1.6 + r.nextDouble() * 1.8,
      shade = r.nextDouble(),
      phase = r.nextDouble() * math.pi * 2,
      lean = (r.nextDouble() - 0.5) * 0.6;

  final double radius, angle, height, width, shade, phase, lean;

  /// In front of the trunk (drawn over the tree) or behind it.
  bool get front => math.sin(angle) * radius > 0.15;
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

class _SceneSeeds {
  _SceneSeeds(int seed) {
    final r = math.Random(seed);
    final blades = List.generate(170, (_) => _Blade(r))
      // Paint far (top of the ellipse) to near.
      ..sort(
        (a, b) => (math.sin(a.angle) * a.radius).compareTo(
          math.sin(b.angle) * b.radius,
        ),
      );
    backBlades = blades.where((b) => !b.front).toList();
    frontBlades = blades.where((b) => b.front).toList();
    particles = List.generate(140, (_) => _Particle(r));
    flowers = List.generate(9, (_) => _Particle(r));
  }

  late final List<_Blade> backBlades;
  late final List<_Blade> frontBlades;
  late final List<_Particle> particles;
  late final List<_Particle> flowers;
}

// ---------------------------------------------------------------------------
// Colours
// ---------------------------------------------------------------------------

bool _snowy(Weather w) => w.kind == WeatherKind.snow;

Color _night(Weather w, Color c, [double amount = 0.45]) =>
    w.isDay ? c : Color.lerp(c, const Color(0xFF0B1528), amount)!;

/// Grass colour for shade 0..1 (dark → light), dulled under grey skies.
Color _grass(Weather w, double shade) {
  var c = Color.lerp(const Color(0xFF2F5E25), const Color(0xFF86B94E), shade)!;
  if (w.kind != WeatherKind.clear && w.kind != WeatherKind.partlyCloudy) {
    c = Color.lerp(c, const Color(0xFF4F5F45), 0.2)!;
  }
  if (_snowy(w)) c = Color.lerp(c, Colors.white, 0.45)!;
  return _night(w, c);
}

/// Lightning flash strength 0..1: two quick flashes every ~6.5 s.
double _flash(Weather w, double t) {
  if (w.kind != WeatherKind.thunder) return 0;
  final ph = t % 6.5;
  if (ph < 0.09) return 1;
  if (ph > 0.18 && ph < 0.3) return 0.6;
  return 0;
}

void _drawBlade(
  Canvas canvas,
  Paint paint,
  Offset base,
  double h,
  double width,
  double tipDx,
) {
  final x = base.dx, y = base.dy;
  final path = Path()
    ..moveTo(x - width / 2, y)
    ..quadraticBezierTo(
      x - width / 4 + tipDx * 0.3,
      y - h * 0.6,
      x + tipDx,
      y - h,
    )
    ..quadraticBezierTo(
      x + width / 4 + tipDx * 0.3,
      y - h * 0.6,
      x + width / 2,
      y,
    )
    ..close();
  canvas.drawPath(path, paint);
}

void _drawBlades(
  Canvas canvas,
  Weather w,
  _Patch patch,
  Iterable<_Blade> blades,
  double t,
) {
  final wind = 1 + w.windKmh / 20;
  final paint = Paint();
  final snowCap = Paint()..color = _night(w, Colors.white);
  for (final b in blades) {
    final base = patch.at(b.radius, b.angle);
    final h = b.height * (_snowy(w) ? 0.6 : 1);
    final sway = math.sin(t * 1.5 + b.phase + b.angle) * 2.2 * wind;
    final tip = b.lean * h + sway;
    paint.color = _grass(w, 0.2 + b.shade * 0.75);
    _drawBlade(canvas, paint, base, h, b.width, tip);
    if (_snowy(w)) {
      canvas.drawCircle(base + Offset(tip, -h + 1), b.width * 0.5, snowCap);
    }
  }
}

// ---------------------------------------------------------------------------
// Behind the tree: sun/moon, clouds, the grass patch, back blades
// ---------------------------------------------------------------------------

class _BackPainter extends CustomPainter {
  _BackPainter(this.w, this.s, this.time) : super(repaint: time);

  final Weather w;
  final _SceneSeeds s;
  final ValueNotifier<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final patch = _Patch(size);
    final clearish =
        w.kind == WeatherKind.clear || w.kind == WeatherKind.partlyCloudy;
    if (clearish) {
      w.isDay ? _sun(canvas, size, t) : _moon(canvas, size, t);
    }
    _clouds(canvas, size, patch, t);
    _ground(canvas, patch, t);
    _drawBlades(canvas, w, patch, s.backBlades, t);
  }

  Offset _sunAt(Size size) => Offset(size.width * 0.78, 52);

  void _sun(Canvas canvas, Size size, double t) {
    final c = _sunAt(size);
    const r = 16.0;
    canvas.drawCircle(
      c,
      r * 3,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFFE27A).withValues(alpha: 0.55),
            const Color(0xFFFFE27A).withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r * 3)),
    );
    final ray = Paint()
      ..color = const Color(0xFFF2B93B)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 12; i++) {
      final a = t * 0.25 + i * math.pi / 6;
      final pulse = 1 + 0.12 * math.sin(t * 2 + i);
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + d * (r + 5), c + d * (r + 5 + 8 * pulse), ray);
    }
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFFFFC93C));
  }

  void _moon(Canvas canvas, Size size, double t) {
    final c = _sunAt(size);
    const r = 14.0;
    final moon = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: c, radius: r)),
      Path()
        ..addOval(Rect.fromCircle(center: c + const Offset(7, -4), radius: r)),
    );
    canvas.drawPath(moon, Paint()..color = const Color(0xFFE8C766));
    // A few twinkling stars around it.
    final star = Paint();
    for (final (dx, dy, ph) in const [
      (-34.0, 10.0, 0.0),
      (-18.0, -22.0, 1.3),
      (26.0, 22.0, 2.1),
      (30.0, -16.0, 3.4),
      (-46.0, -12.0, 4.2),
    ]) {
      final tw = 0.5 + 0.5 * math.sin(t * 2 + ph);
      star.color = const Color(0xFFE8C766).withValues(alpha: 0.4 + 0.6 * tw);
      canvas.drawCircle(c + Offset(dx, dy), 1.2 + tw, star);
    }
  }

  void _clouds(Canvas canvas, Size size, _Patch patch, double t) {
    final (count, color) = switch (w.kind) {
      WeatherKind.clear => (0, Colors.white),
      WeatherKind.partlyCloudy => (2, Colors.white),
      WeatherKind.cloudy => (3, const Color(0xFFE4E8EB)),
      WeatherKind.fog => (2, const Color(0xFFE8EAEA)),
      WeatherKind.drizzle => (3, const Color(0xFFCDD4D9)),
      WeatherKind.rain => (3, const Color(0xFFAAB3BA)),
      WeatherKind.snow => (3, const Color(0xFFE1E6EA)),
      WeatherKind.thunder => (3, const Color(0xFF6B737C)),
    };
    if (count == 0) return;
    final flash = _flash(w, t);
    final body = Paint()
      ..color = Color.lerp(
        _night(w, color, 0.3),
        const Color(0xFFFFF6D0),
        flash * 0.7,
      )!;
    final shade = Paint()
      ..color = Color.lerp(_night(w, color, 0.3), Colors.black, 0.12)!;
    const puffs = [
      (-26.0, 6.0, 15.0),
      (0.0, -4.0, 21.0),
      (24.0, 4.0, 16.0),
      (8.0, 12.0, 14.0),
      (-10.0, 12.0, 13.0),
    ];
    // Clouds bob gently in a row over the tree.
    for (var i = 0; i < count; i++) {
      final f = count == 1 ? 0.5 : i / (count - 1);
      final drift = math.sin(t * 0.3 * (1 + w.windKmh / 30) + i * 2.1) * 10;
      final x = patch.left + patch.width * (0.12 + 0.76 * f) + drift;
      final y = 46 + (i.isOdd ? 14 : 0) + math.sin(t * 0.8 + i) * 2;
      final k = 0.85 + 0.25 * ((i * 37) % 5) / 4;
      for (final (dx, dy, r) in puffs) {
        canvas.drawCircle(Offset(x + dx * k, y + dy * k + 3), r * k, shade);
      }
      for (final (dx, dy, r) in puffs) {
        canvas.drawCircle(Offset(x + dx * k, y + dy * k), r * k, body);
      }
    }
  }

  void _ground(Canvas canvas, _Patch p, double t) {
    final snowy = _snowy(w);

    // Soft shadow under the patch.
    canvas.drawOval(
      p.top.shift(Offset(0, p.thickness + 6)).inflate(4),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    // Earth slab: lower ellipse + the band between the two.
    final soil = _night(w, const Color(0xFF7A5634));
    final soilDark = _night(w, const Color(0xFF5C3F25));
    final lower = p.top.shift(Offset(0, p.thickness));
    canvas.drawOval(lower, Paint()..color = soilDark);
    canvas.drawRect(
      Rect.fromLTRB(p.top.left, p.center.dy, p.top.right, lower.center.dy),
      Paint()
        ..shader = LinearGradient(colors: [soilDark, soil, soilDark])
            .createShader(p.top),
    );

    // Grass (or snow) top.
    final topLight = snowy ? const Color(0xFFF7FAFC) : _grass(w, 0.85);
    final topDark = snowy ? const Color(0xFFD5DEE6) : _grass(w, 0.35);
    canvas.drawOval(
      p.top,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.2, -0.4),
          radius: 0.9,
          colors: [_night(w, topLight), _night(w, topDark)],
        ).createShader(p.top),
    );

    // Puddle with ripples while it rains.
    if (w.kind == WeatherKind.rain || w.kind == WeatherKind.thunder) {
      final rect = Rect.fromCenter(
        center: p.at(0.55, 2.6),
        width: p.rx * 0.45,
        height: p.ry * 0.4,
      );
      canvas.drawOval(
        rect,
        Paint()
          ..color = _night(w, const Color(0xFF8FB0C6)).withValues(alpha: 0.8),
      );
      final ph = (t * 1.2) % 1;
      canvas.drawOval(
        Rect.fromCenter(
          center: rect.center,
          width: rect.width * 0.8 * ph,
          height: rect.height * 0.8 * ph,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.white.withValues(alpha: 0.7 * (1 - ph)),
      );
    }

    // A few flowers when it isn't snowing or storming.
    if (!snowy && w.kind != WeatherKind.thunder) {
      final flower = Paint();
      const colors = [Color(0xFFFFF7E0), Color(0xFFF2C14E), Color(0xFFE8A0BF)];
      for (final f in s.flowers) {
        flower.color = _night(w, colors[(f.size * 3).floor() % 3]);
        canvas.drawCircle(
          p.at(0.3 + f.y * 0.6, f.x * math.pi * 2),
          1.8,
          flower,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BackPainter old) => old.w != w;
}

// ---------------------------------------------------------------------------
// In front of the tree: front blades, precipitation, fog, lightning
// ---------------------------------------------------------------------------

class _FrontPainter extends CustomPainter {
  _FrontPainter(this.w, this.s, this.time) : super(repaint: time);

  final Weather w;
  final _SceneSeeds s;
  final ValueNotifier<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final patch = _Patch(size);
    _drawBlades(canvas, w, patch, s.frontBlades, t);
    switch (w.kind) {
      case WeatherKind.rain || WeatherKind.thunder:
        _rain(canvas, patch, t, length: 12, speed: 1.4, alpha: 0.6);
      case WeatherKind.drizzle:
        _rain(canvas, patch, t, length: 6, speed: 1.0, alpha: 0.5);
      case WeatherKind.snow:
        _snow(canvas, patch, t);
      case WeatherKind.fog:
        _fog(canvas, patch, t);
      default:
        break;
    }
    _lightning(canvas, patch, t);
  }

  /// Falling stuff starts under the clouds and stops at the grass.
  double _fallY(_Patch p, double frac) {
    const top = 70.0;
    final bottom = p.center.dy + p.ry * 0.3;
    return top + frac * (bottom - top);
  }

  void _rain(
    Canvas canvas,
    _Patch p,
    double t, {
    required double length,
    required double speed,
    required double alpha,
  }) {
    final n = (s.particles.length * (0.3 + 0.7 * w.intensity)).round();
    final slant = (w.windKmh / 40).clamp(0.05, 0.4);
    final paint = Paint()
      ..color = const Color(0xFF4E86B5).withValues(alpha: alpha)
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    final splash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final p0 in s.particles.take(n)) {
      final frac = (p0.y + t * speed * p0.speed * 0.6) % 1;
      final y = _fallY(p, frac);
      final x = p.left + p0.x * p.width + slant * (y - 70);
      final l = length * (0.7 + p0.size * 0.6);
      final a = frac > 0.9 ? (1 - frac) * 10 : 1.0; // fade into the grass
      paint.color = paint.color.withValues(alpha: alpha * a);
      canvas.drawLine(Offset(x, y - l), Offset(x + slant * l, y), paint);
    }
    // Little splashes on the grass.
    for (final p0 in s.particles.take(n ~/ 6)) {
      final ph = (t * 1.5 + p0.phase) % 1;
      final c = p.at(math.sqrt(p0.y) * 0.9, p0.x * math.pi * 2);
      splash.color = const Color(0xFFDCEBF5).withValues(alpha: 0.9 * (1 - ph));
      canvas.drawOval(
        Rect.fromCenter(center: c, width: 8 * ph, height: 3 * ph),
        splash,
      );
    }
  }

  void _snow(Canvas canvas, _Patch p, double t) {
    final n = (s.particles.length * (0.35 + 0.65 * w.intensity)).round();
    final flake = Paint()..color = Colors.white;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = const Color(0xFF9FB2C2).withValues(alpha: 0.7);
    for (final p0 in s.particles.take(n)) {
      final frac = (p0.y + t * 0.07 * p0.speed) % 1;
      final y = _fallY(p, frac);
      final x =
          p.left +
          p0.x * p.width +
          math.sin(t * 1.1 + p0.phase) * 7 * (0.5 + p0.size);
      final r = 1.5 + p0.size * 2;
      canvas.drawCircle(Offset(x, y), r, flake);
      canvas.drawCircle(Offset(x, y), r, edge);
    }
  }

  void _fog(Canvas canvas, _Patch p, double t) {
    final paint = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    for (var i = 0; i < 3; i++) {
      final y = p.center.dy - 20 - i * 42;
      final dx = math.sin(t * 0.25 + i * 1.7) * p.rx * 0.25;
      paint.color = const Color(0xFFB8C2C8)
          .withValues(alpha: (0.3 + 0.25 * w.intensity) * (1 - i * 0.2));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(p.center.dx + dx, y),
            width: p.rx * (2.4 - i * 0.3),
            height: 18,
          ),
          const Radius.circular(20),
        ),
        paint,
      );
    }
  }

  void _lightning(Canvas canvas, _Patch p, double t) {
    final flash = _flash(w, t);
    if (flash == 0) return;
    // A bolt from the clouds, in a different spot each time.
    final r = math.Random((t / 6.5).floor());
    var pt = Offset(p.left + p.width * (0.15 + r.nextDouble() * 0.7), 70);
    final bolt = Path()..moveTo(pt.dx, pt.dy);
    while (pt.dy < p.center.dy - p.ry * 2) {
      pt += Offset((r.nextDouble() - 0.5) * 24, 10 + r.nextDouble() * 14);
      bolt.lineTo(pt.dx, pt.dy);
    }
    canvas.drawPath(
      bolt,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = const Color(0xFFFFE680).withValues(alpha: 0.35 * flash)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(
      bolt,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = const Color(0xFFF5C518).withValues(alpha: flash),
    );
  }

  @override
  bool shouldRepaint(_FrontPainter old) => old.w != w;
}
