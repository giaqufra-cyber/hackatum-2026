import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('partner shops from the backend give trees all over town their '
      'shops', () async {
    final client = MockClient((req) async {
      return switch (req.url.path) {
        '/trees/5' => http.Response(
          jsonEncode({'id': 5, 'latitude': 48.1100, 'longitude': 11.5200}),
          200,
        ),
        '/shops' => http.Response(
          jsonEncode([
            {
              'id': 'c5',
              'name': 'Café Ahorn',
              'kind': 'cafe',
              'address': 'Sendling',
              'lat': 48.1110,
              'lon': 11.5200,
              'items': ['coffee', 'water', 'brezn'],
            },
            // Unknown kinds are skipped
            {
              'id': 'x',
              'name': 'Bar',
              'kind': 'bar',
              'lat': 48.11,
              'lon': 11.52,
              'items': ['beer'],
            },
          ]),
          200,
        ),
        _ => http.Response('[]', 200),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    final pilot = store.shops.length;
    await store.syncAdoption(5);
    final t = store.tree('T-5');
    expect(t.hasPartner, isFalse); // far from the pilot shops

    await store.loadShops();
    expect(store.shops.length, pilot + 1);
    expect(t.shopIds, ['c5']);
    expect(store.shop('c5').name, 'Café Ahorn');
    expect(store.shopsFor(t).single.items.map((i) => i.name), [
      'coffee',
      'water',
      'brezn',
    ]);
  });
}
