import 'package:flutter/material.dart';

import '../data/auth.dart';
import '../data/weather.dart';
import '../theme.dart';
import 'tree_model_view.dart';

/// The tree's 3D model (`GET /trees/<id>/model`) with the current weather
/// (`GET /weather`) built in: low-poly clouds, sun or moon, rain, snow, fog or
/// lightning, animated. The sky behind it takes a matching flat colour, and a
/// chip shows the temperature.
///
/// Tap the weather chip to preview other weather (demo); the tap after the
/// last kind returns to the live weather. The season and time chips next to
/// it cycle through the seasonal and festival looks and the times of day the
/// same way. While the new model loads, the old one (and its sky) stays and
/// the tapped chip spins.
class TreeWeatherView extends StatefulWidget {
  const TreeWeatherView({
    super.key,
    required this.backendId,
    required this.fallback,
    this.envelopes = 0,
    this.personal = 0,
    this.treePosts = 0,
    this.gifts = const [],
  });

  final int backendId;

  /// Cream envelopes pinned to the trunk, for unread notes on the tree.
  final int envelopes;

  /// Red envelopes, for personal messages ([envelopes] + this is at most 3).
  final int personal;

  /// Green envelopes, for the tree's own posts.
  final int treePosts;

  /// Gifts hanging from the crown, as item names (`brezn`, …), oldest first.
  final List<String> gifts;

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

  /// Time preview: index into [DayTime.values], or null for now.
  int? _demoTime;

  /// Season preview: index into [TreeSeason.values], or null for today's.
  int? _season;

  /// The chip whose model is loading (it spins), or null.
  _ChipKind? _loading;

  /// The weather of the model on screen, for the sky behind it.
  Weather? _shownWeather;

  static const _fallbackWeather = Weather(
    kind: WeatherKind.clear,
    intensity: 0,
    time: DayTime.day,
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

  bool get _demo => _demoKind != null || _demoTime != null;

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
    if (_demoTime != null) w = w.copyWith(time: DayTime.values[_demoTime!]);
    return w;
  }

  void _cycleWeather() => setState(() {
    _loadingNext(_ChipKind.weather);
    final next = (_demoKind ?? -1) + 1;
    _demoKind = next >= WeatherKind.values.length ? null : next;
  });

  void _cycleSeason() => setState(() {
    _loadingNext(_ChipKind.season);
    final next = (_season ?? -1) + 1;
    _season = next >= TreeSeason.values.length ? null : next;
  });

  void _cycleTime() => setState(() {
    _loadingNext(_ChipKind.time);
    final next = (_demoTime ?? -1) + 1;
    _demoTime = next >= DayTime.values.length ? null : next;
  });

  /// Keeps the sky of the model on screen until the next one is there.
  void _loadingNext(_ChipKind chip) {
    if (_loading == null) _shownWeather = _weather;
    _loading = chip;
  }

  void _onShown() {
    if (_loading != null) setState(() => _loading = null);
  }

  @override
  Widget build(BuildContext context) {
    final w = _weather;
    final season = _season == null ? null : TreeSeason.values[_season!];
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      margin: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: _sky(_loading != null ? _shownWeather : w),
        borderRadius: BorderRadius.circular(24),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Waits for the weather, so the model is fetched once with the
          // right sky; another weather (or a demo preview) loads another one
          // into the same view.
          if (_done || _demo)
            TreeModelView(
              key: ValueKey('model-${widget.backendId}'),
              onShown: _onShown,
              backendId: widget.backendId,
              weather: w,
              envelopes: widget.envelopes,
              personal: widget.personal,
              treePosts: widget.treePosts,
              gifts: widget.gifts,
              mode: season?.name,
              fallback: widget.fallback,
            ),
          Positioned(
            left: 10,
            top: 10,
            right: 10,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _Chip(
                  icon: _weatherIcon(w),
                  text: _weatherText(w),
                  tooltip: 'Tap to preview other weather',
                  loading: _loading == _ChipKind.weather,
                  onTap: _cycleWeather,
                ),
                _Chip(
                  icon: (season ?? TreeSeason.today()).icon,
                  text: (season ?? TreeSeason.today()).label,
                  tooltip: 'Tap to preview other seasons',
                  loading: _loading == _ChipKind.season,
                  onTap: _cycleSeason,
                ),
                _Chip(
                  icon: _timeIcon((w ?? _fallbackWeather).time),
                  text: _timeLabel((w ?? _fallbackWeather).time),
                  tooltip: 'Tap to preview other times of day',
                  loading: _loading == _ChipKind.time,
                  onTap: _cycleTime,
                ),
              ],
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
                    fontSize: 11,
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

  String _weatherText(Weather? w) {
    if (!_done && !_demo) return 'Checking the sky…';
    if (w == null) return 'Weather unavailable';
    if (_demo) return w.label;
    return '${w.temperatureC.round()}° · ${w.label}';
  }

  static IconData _weatherIcon(Weather? w) => switch (w?.kind) {
    null => Icons.cloud_off_outlined,
    WeatherKind.clear =>
      w!.isDay ? Icons.wb_sunny_rounded : Icons.nightlight_round,
    WeatherKind.partlyCloudy => Icons.wb_cloudy_outlined,
    WeatherKind.cloudy => Icons.cloud_rounded,
    WeatherKind.fog => Icons.foggy,
    WeatherKind.drizzle => Icons.grain,
    WeatherKind.rain => Icons.water_drop_rounded,
    WeatherKind.snow => Icons.ac_unit_rounded,
    WeatherKind.thunder => Icons.thunderstorm_rounded,
  };

  static String _timeLabel(DayTime t) => switch (t) {
    DayTime.morning => 'Morning',
    DayTime.day => 'Day',
    DayTime.evening => 'Evening',
    DayTime.night => 'Night',
  };

  static IconData _timeIcon(DayTime t) => switch (t) {
    DayTime.morning => Icons.wb_twilight,
    DayTime.day => Icons.light_mode_outlined,
    DayTime.evening => Icons.nights_stay_outlined,
    DayTime.night => Icons.bedtime_outlined,
  };

  /// Flat sky colour, like the flat-shaded model: per weather, warmer in the
  /// morning and evening, dark at night.
  static Color _sky(Weather? w) {
    if (w == null) return const Color(0xFFDCEBF3);
    final day = _daySky(w.kind);
    return switch (w.time) {
      DayTime.morning => Color.lerp(day, const Color(0xFFFAD7B5), 0.45)!,
      DayTime.day => day,
      DayTime.evening => Color.lerp(day, const Color(0xFFF2A57E), 0.5)!,
      DayTime.night => switch (w.kind) {
        WeatherKind.clear ||
        WeatherKind.partlyCloudy => const Color(0xFF1E2B47),
        _ => const Color(0xFF2A3342),
      },
    };
  }

  static Color _daySky(WeatherKind kind) {
    return switch (kind) {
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

/// The looks the backend can give a tree (`GET /trees/<id>/model?mode=`).
enum TreeSeason {
  spring('Spring', Icons.local_florist),
  summer('Summer', Icons.park),
  autumn('Autumn', Icons.eco),
  winter('Winter', Icons.ac_unit_rounded),
  christmas('Christmas', Icons.card_giftcard),
  easter('Easter', Icons.egg_outlined),
  oktoberfest('Oktoberfest', Icons.sports_bar),
  halloween('Halloween', Icons.dark_mode_outlined),
  silvester('Silvester', Icons.celebration);

  const TreeSeason(this.label, this.icon);
  final String label;
  final IconData icon;

  /// Today's season as the backend picks it (meteorological seasons:
  /// spring from March, summer from June, autumn from September, winter
  /// from December).
  static TreeSeason today([DateTime? now]) =>
      switch ((now ?? DateTime.now()).month) {
        3 || 4 || 5 => spring,
        6 || 7 || 8 => summer,
        9 || 10 || 11 => autumn,
        _ => winter,
      };
}

enum _ChipKind { weather, season, time }

/// A small white pill on the sky (weather, season, time of day). Spins
/// instead of its icon while [loading] its model.
class _Chip extends StatelessWidget {
  const _Chip({
    required this.icon,
    required this.text,
    required this.tooltip,
    required this.onTap,
    this.loading = false,
  });

  final IconData icon;
  final String text;
  final String tooltip;
  final VoidCallback onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: RatschColors.card.withValues(alpha: 0.85),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 15,
                  child: loading
                      ? Padding(
                          padding: const EdgeInsets.all(1.5),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: RatschColors.forest,
                          ),
                        )
                      : Icon(icon, size: 15, color: RatschColors.ink),
                ),
                const SizedBox(width: 5),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: RatschColors.ink,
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
