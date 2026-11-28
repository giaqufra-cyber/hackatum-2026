import 'dart:convert';

import 'package:http/http.dart' as http;

/// What the sky is doing, simplified for drawing the tree scene.
enum WeatherKind {
  clear,
  partlyCloudy,
  cloudy,
  fog,
  drizzle,
  rain,
  snow,
  thunder,
}

/// Current weather at a tree, from Open-Meteo (free, no API key,
/// data CC BY 4.0 — attribute "Open-Meteo").
class Weather {
  const Weather({
    required this.kind,
    required this.intensity,
    required this.isDay,
    required this.temperatureC,
    required this.windKmh,
  });

  final WeatherKind kind;

  /// 0..1 — how hard it rains/snows (drives particle count).
  final double intensity;
  final bool isDay;
  final double temperatureC;
  final double windKmh;

  Weather copyWith({WeatherKind? kind, double? intensity, bool? isDay}) =>
      Weather(
        kind: kind ?? this.kind,
        intensity: intensity ?? this.intensity,
        isDay: isDay ?? this.isDay,
        temperatureC: temperatureC,
        windKmh: windKmh,
      );

  String get label => switch (kind) {
    WeatherKind.clear => isDay ? 'Sunny' : 'Clear night',
    WeatherKind.partlyCloudy => 'Partly cloudy',
    WeatherKind.cloudy => 'Overcast',
    WeatherKind.fog => 'Foggy',
    WeatherKind.drizzle => 'Drizzle',
    WeatherKind.rain => 'Rain',
    WeatherKind.snow => 'Snow',
    WeatherKind.thunder => 'Thunderstorm',
  };

  /// Name of the kind for `GET /trees/<id>/model?weather=…`.
  String get apiName => switch (kind) {
    WeatherKind.partlyCloudy => 'partly_cloudy',
    _ => kind.name,
  };

  /// Maps a WMO weather code (as used by Open-Meteo) to a kind + intensity.
  static (WeatherKind, double) fromWmo(int code) => switch (code) {
    0 || 1 => (WeatherKind.clear, 0),
    2 => (WeatherKind.partlyCloudy, 0),
    3 => (WeatherKind.cloudy, 0),
    45 || 48 => (WeatherKind.fog, 0.7),
    51 || 56 => (WeatherKind.drizzle, 0.3),
    53 => (WeatherKind.drizzle, 0.5),
    55 || 57 => (WeatherKind.drizzle, 0.7),
    61 || 80 => (WeatherKind.rain, 0.45),
    63 || 66 || 81 => (WeatherKind.rain, 0.75),
    65 || 67 || 82 => (WeatherKind.rain, 1),
    71 || 77 => (WeatherKind.snow, 0.4),
    73 || 85 => (WeatherKind.snow, 0.7),
    75 || 86 => (WeatherKind.snow, 1),
    95 => (WeatherKind.thunder, 0.8),
    96 || 99 => (WeatherKind.thunder, 1),
    _ => (WeatherKind.cloudy, 0),
  };
}

/// Fetches current weather; results are cached per ~1 km cell for 15 minutes.
class WeatherService {
  WeatherService._();

  static final _cache = <String, (DateTime, Future<Weather>)>{};
  static const _maxAge = Duration(minutes: 15);

  static Future<Weather> current(double lat, double lon) {
    final key = '${lat.toStringAsFixed(2)},${lon.toStringAsFixed(2)}';
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.$1) < _maxAge) {
      return hit.$2;
    }
    final future = _fetch(lat, lon);
    _cache[key] = (DateTime.now(), future);
    future.then<void>(
      (_) {},
      onError: (Object _) => _cache.remove(key), // retry next time
    );
    return future;
  }

  static Future<Weather> _fetch(double lat, double lon) async {
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': lat.toStringAsFixed(4),
      'longitude': lon.toStringAsFixed(4),
      'current': 'temperature_2m,weather_code,is_day,wind_speed_10m',
      'timezone': 'auto',
    });
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Open-Meteo: HTTP ${res.statusCode}');
    }
    final cur =
        (jsonDecode(res.body) as Map<String, dynamic>)['current']
            as Map<String, dynamic>;
    final (kind, intensity) = Weather.fromWmo(
      (cur['weather_code'] as num).toInt(),
    );
    return Weather(
      kind: kind,
      intensity: intensity,
      isDay: (cur['is_day'] as num?) != 0,
      temperatureC: (cur['temperature_2m'] as num?)?.toDouble() ?? 0,
      windKmh: (cur['wind_speed_10m'] as num?)?.toDouble() ?? 0,
    );
  }
}
