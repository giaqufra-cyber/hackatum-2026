import 'api.dart';

/// What the sky is doing, simplified for drawing the tree scene. The names
/// match `kind` of `GET /weather` and `weather` of `GET /trees/<id>/model`.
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

/// Current weather in Munich, from the backend (`GET /weather`, which gets it
/// from Open-Meteo: data CC BY 4.0, attribute "Open-Meteo").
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

  /// Identifies the tree model drawn with this weather (for caching it).
  String get modelKey =>
      '${kind.name}-${isDay ? 'day' : 'night'}-${(intensity * 100).round()}';

  factory Weather.fromJson(Map<String, dynamic> json) => Weather(
    kind: WeatherKind.values.byName(json['kind'] as String),
    intensity: (json['intensity'] as num).toDouble(),
    isDay: json['is_day'] as bool,
    temperatureC: (json['temperature_c'] as num).toDouble(),
    windKmh: (json['wind_speed_kmh'] as num).toDouble(),
  );
}

/// Fetches the current weather from the backend (`GET /weather`), reused
/// for 10 minutes (the backend caches it too).
class WeatherService {
  WeatherService._();

  static (DateTime, Future<Weather>)? _cache;
  static const _maxAge = Duration(minutes: 10);

  static Future<Weather> current(ApiClient api) {
    final hit = _cache;
    if (hit != null && DateTime.now().difference(hit.$1) < _maxAge) {
      return hit.$2;
    }
    final future = api.weather().then(Weather.fromJson);
    _cache = (DateTime.now(), future);
    future.then<void>(
      (_) {},
      onError: (Object _) => _cache = null, // retry next time
    );
    return future;
  }
}
