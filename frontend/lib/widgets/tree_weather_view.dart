import 'package:flutter/material.dart';

import '../data/auth.dart';
import '../data/weather.dart';
import 'tree_model_view.dart';

/// The tree's 3D model (`GET /trees/<id>/model`) with the current weather
/// (`GET /weather`) built in: low-poly clouds, sun or moon, rain, snow, fog or
/// lightning, animated. The sky behind it takes a matching flat colour, and a
/// chip shows the temperature.
///
/// Tap the weather chip to preview other weather (demo), long-press it to
/// toggle day/night; the tap after the last kind returns to the live weather.
class TreeWeatherView extends StatefulWidget {
  const TreeWeatherView({
    super.key,
    required this.backendId,
    required this.fallback,
  });

  final int backendId;

  /// Shown when the model can't be loaded.
  final Widget fallback;

  @override
  State<TreeWeatherView> createState() => _TreeWeatherViewState();
}

class _TreeWeatherViewState extends State<TreeWeatherView> {
  Weather? _live;
  bool _done = false;

  /// Demo override: index into [WeatherKind.values], or null for live.
  int? _demoKind;
  bool? _demoDay;

  static const _fallbackWeather = Weather(
    kind: WeatherKind.clear,
    intensity: 0,
    isDay: true,
    temperatureC: 0,
    windKmh: 0,
  );

  @override
  void initState() {
    super.initState();
    WeatherService.current(AuthScope.read(context).api).then(
      (w) {
        if (mounted) {
          setState(() {
            _live = w;
            _done = true;
          });
        }
      },
      onError: (Object _) {
        if (mounted) setState(() => _done = true); // show the plain tree
      },
    );
  }

  bool get _demo => _demoKind != null || _demoDay != null;

  /// What to show: the live weather, a demo preview, or nothing (no weather
  /// known yet).
  Weather? get _weather {
    var w = _live;
    if (!_demo) return w;
    w ??= _fallbackWeather;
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

  void _toggleDay() =>
      setState(() => _demoDay = !(_weather ?? _fallbackWeather).isDay);

  @override
  Widget build(BuildContext context) {
    final w = _weather;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      margin: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: _sky(w),
        borderRadius: BorderRadius.circular(24),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Waits for the weather, so the model is fetched once with the
          // right sky; another weather (or a demo preview) loads another one.
          if (_done || _demo)
            TreeModelView(
              key: ValueKey(
                'model-${widget.backendId}-${w?.kind.name}-${w?.isDay}',
              ),
              backendId: widget.backendId,
              weather: w,
              fallback: widget.fallback,
            ),
          Positioned(
            left: 10,
            top: 10,
            child: _WeatherChip(
              weather: w,
              loading: !_done,
              demo: _demo,
              onTap: _cycleWeather,
              onLongPress: _toggleDay,
            ),
          ),
          if (_live != null && !_demo)
            Positioned(
              right: 12,
              bottom: 6,
              child: IgnorePointer(
                child: Text(
                  'Weather: Open-Meteo',
                  style: TextStyle(
                    fontSize: 9,
                    color: w?.isDay == false
                        ? Colors.white70
                        : const Color(0xFF6E7869),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Flat sky colour, like the flat-shaded model.
  static Color _sky(Weather? w) {
    if (w == null) return const Color(0xFFDCEBF3);
    if (!w.isDay) {
      return switch (w.kind) {
        WeatherKind.clear ||
        WeatherKind.partlyCloudy => const Color(0xFF1E2B47),
        _ => const Color(0xFF2A3342),
      };
    }
    return switch (w.kind) {
      WeatherKind.clear => const Color(0xFFCDE8F8),
      WeatherKind.partlyCloudy => const Color(0xFFD6E9F3),
      WeatherKind.cloudy => const Color(0xFFDDE3E8),
      WeatherKind.fog => const Color(0xFFE4E8EB),
      WeatherKind.drizzle => const Color(0xFFD0D8DF),
      WeatherKind.rain => const Color(0xFFC2CCD5),
      WeatherKind.snow => const Color(0xFFE5ECF1),
      WeatherKind.thunder => const Color(0xFF9EA8B3),
    };
  }
}

class _WeatherChip extends StatelessWidget {
  const _WeatherChip({
    required this.weather,
    required this.loading,
    required this.demo,
    required this.onTap,
    required this.onLongPress,
  });

  final Weather? weather;
  final bool loading;
  final bool demo;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  IconData get _icon => switch (weather?.kind) {
    null => Icons.cloud_off_outlined,
    WeatherKind.clear =>
      weather!.isDay ? Icons.wb_sunny_rounded : Icons.nightlight_round,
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
    final w = weather;
    final String text;
    if (loading && !demo) {
      text = 'Checking the sky…';
    } else if (w == null) {
      text = 'Weather unavailable';
    } else if (demo) {
      text = '${w.label} · preview';
    } else {
      text = '${w.temperatureC.round()}° · ${w.label}';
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
