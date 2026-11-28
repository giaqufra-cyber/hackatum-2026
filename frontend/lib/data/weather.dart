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

/// Time of day for drawing the scene. The names match `time` of
/// `GET /trees/<id>/model`.
enum DayTime {
  morning,
  day,
  evening,
  night;

  /// From `is_day` of `GET /weather` and the hour in Munich: the first
  /// hours of daylight are morning, from 17:00 it's evening.
  static DayTime of({required bool isDay, required int hour}) => !isDay
      ? night
      : hour < 10
      ? morning
      : hour >= 17
      ? evening
      : day;
}

/// Current weather in Munich, from the backend (`GET /weather`, which gets it
/// from Open-Meteo: data CC BY 4.0, attribute "Open-Meteo").
class Weather {
  const Weather({
    required this.kind,
    required this.intensity,
    required this.time,
    required this.temperatureC,
    required this.windKmh,
  });

  final WeatherKind kind;

  /// 0..1 — how hard it rains/snows (drives particle count).
  final double intensity;
  final DayTime time;
  bool get isDay => time != DayTime.night;
  final double temperatureC;
  final double windKmh;

  Weather copyWith({WeatherKind? kind, double? intensity, DayTime? time}) =>
      Weather(
        kind: kind ?? this.kind,
        intensity: intensity ?? this.intensity,
        time: time ?? this.time,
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
      '${kind.name}-${time.name}-${(intensity * 100).round()}';

  /// [now] is the local time (the app is used in Munich).
  factory Weather.fromJson(Map<String, dynamic> json, {DateTime? now}) =>
      Weather(
        kind: WeatherKind.values.byName(json['kind'] as String),
        intensity: (json['intensity'] as num).toDouble(),
        time: DayTime.of(
          isDay: json['is_day'] as bool,
          hour: (now ?? DateTime.now()).hour,
        ),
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
    final future = api.weather().then((json) => Weather.fromJson(json));
    _cache = (DateTime.now(), future);
    future.then<void>(
      (_) {},
      onError: (Object _) => _cache = null, // retry next time
    );
    return future;
  }
}
