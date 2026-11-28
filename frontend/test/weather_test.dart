import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/weather.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('weather comes from GET /weather and is drawn into the model', () async {
    final requests = <Uri>[];
    final client = MockClient((req) async {
      requests.add(req.url);
      if (req.url.path == '/weather') {
        return http.Response(
          jsonEncode({
            'location': 'Munich',
            'kind': 'partlyCloudy',
            'intensity': 0.45,
            'temperature_c': 12.6,
            'wind_speed_kmh': 8.2,
            'is_day': false,
            'observed_at': '2026-11-28T12:00:00Z',
            'weather_code': 2,
            'source': 'Open-Meteo',
          }),
          200,
        );
      }
      return http.Response.bytes(Uint8List(4), 200);
    });
    final api = ApiClient(client: client)..token = 'secret';

    final w = await WeatherService.current(api);
    expect(w.kind, WeatherKind.partlyCloudy);
    expect(w.isDay, isFalse);
    expect(w.temperatureC, 12.6);
    expect(w.modelKey, 'partlyCloudy-night-45');
    // Reused, not fetched again.
    await WeatherService.current(api);
    expect(requests.where((u) => u.path == '/weather'), hasLength(1));

    await api.treeModel(
      7,
      weather: w.kind.name,
      intensity: w.intensity,
      time: w.time.name,
    );
    expect(requests.last.path, '/trees/7/model');
    expect(requests.last.queryParameters, {
      'weather': 'partlyCloudy',
      'intensity': '0.45',
      'time': 'night',
    });
  });

  test(
    'time of day: night from the backend, morning and evening by the hour',
    () {
      expect(DayTime.of(isDay: false, hour: 13), DayTime.night);
      expect(DayTime.of(isDay: true, hour: 8), DayTime.morning);
      expect(DayTime.of(isDay: true, hour: 13), DayTime.day);
      expect(DayTime.of(isDay: true, hour: 18), DayTime.evening);
    },
  );
}
