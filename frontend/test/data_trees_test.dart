import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('loads only the visible tiles, once each', () async {
    final requests = <Uri>[];
    final client = MockClient((req) async {
      requests.add(req.url);
      final south = double.parse(req.url.queryParameters['south']!);
      final west = double.parse(req.url.queryParameters['west']!);
      // One tree in the middle of every requested tile.
      return http.Response(
        jsonEncode([
          {
            'id': requests.length,
            'latitude': south + 0.005,
            'longitude': west + 0.005,
            'type': 'Tilia cordata',
            'height': 12.0,
            'has_model': false,
          },
        ]),
        200,
      );
    });
    final store = DataTreeStore(ApiClient(client: client)..token = 't');

    // Box covering exactly 2 x 1 tiles.
    void ask() =>
        store.request(south: 48.141, west: 11.561, north: 48.149, east: 11.579);
    ask();
    await pumpEventQueue();
    expect(requests, hasLength(2));
    expect(requests.first.path, '/trees');

    ask(); // panning back: nothing refetched
    await pumpEventQueue();
    expect(requests, hasLength(2));

    final trees = store.treesInBox(
      south: 48.14,
      west: 11.56,
      north: 48.15,
      east: 11.58,
    );
    expect(trees, hasLength(2));
    expect(trees.first.type, 'Tilia cordata');
  });

  test('does nothing without a login', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('[]', 200);
    });
    DataTreeStore(ApiClient(client: client))
        .request(south: 48.14, west: 11.56, north: 48.15, east: 11.58);
    await pumpEventQueue();
    expect(calls, 0);
  });
}
