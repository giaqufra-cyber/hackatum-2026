import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('a backend tree shows its adopters, you as "You"', () async {
    var fetches = 0;
    final client = MockClient((req) async {
      return switch ('${req.method} ${req.url.path}') {
        'GET /trees/5' => http.Response(
          jsonEncode({
            'id': 5,
            'latitude': 48.149,
            'longitude': 11.569,
            'type': 'Tilia cordata',
            'adopter_count': 2,
          }),
          200,
        ),
        'GET /trees/5/adopters' => () {
          fetches++;
          return http.Response(
            jsonEncode([
              {
                'id': 1,
                'username': 'alice',
                'adopted_at': '2026-11-28T04:13:50Z',
              },
              {'id': 2, 'username': 'bob', 'adopted_at': null},
            ]),
            200,
          );
        }(),
        _ => http.Response('<p>Not found</p>', 404),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await store.syncAdoption(5);
    final t = store.tree('T-5');

    expect(store.communityOf(t, myUsername: 'bob'), isNull); // loading
    await pumpEventQueue();
    final members = store.communityOf(t, myUsername: 'bob')!;
    expect(members.map((m) => m.name), ['alice', 'You']);
    expect(members.first.since, DateTime.utc(2026, 11, 28, 4, 13, 50));
    expect(t.communitySize, 2);
    expect(fetches, 1);
  });
}
