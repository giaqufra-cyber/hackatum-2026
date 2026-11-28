import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/widgets/tree_weather_view.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('today\'s season matches the backend (meteorological seasons)', () {
    expect(TreeSeason.today(DateTime(2026, 2, 28)), TreeSeason.winter);
    expect(TreeSeason.today(DateTime(2026, 3, 1)), TreeSeason.spring);
    expect(TreeSeason.today(DateTime(2026, 8, 31)), TreeSeason.summer);
    expect(TreeSeason.today(DateTime(2026, 11, 28)), TreeSeason.autumn);
    expect(TreeSeason.today(DateTime(2026, 12, 1)), TreeSeason.winter);
  });

  test('a season preview asks the backend for that look', () async {
    final urls = <Uri>[];
    final api = ApiClient(
      client: MockClient((req) async {
        urls.add(req.url);
        return http.Response.bytes(Uint8List(4), 200);
      }),
    )..token = 'secret';
    await api.treeModel(5, mode: TreeSeason.christmas.name, weather: 'snow');
    expect(urls.single.queryParameters['mode'], 'christmas');
    await api.treeModel(5);
    expect(urls.last.queryParameters, isNot(contains('mode')));
  });
}
