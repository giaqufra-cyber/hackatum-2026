import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _tree(int id, {int adopters = 0}) => {
  'id': id,
  'latitude': 48.149,
  'longitude': 11.569,
  'type': 'Tilia cordata',
  'height': 12.0,
  'adopter_count': adopters,
};

void main() {
  test('adoption goes through the backend when logged in', () async {
    final requests = <String>[];
    final client = MockClient((req) async {
      requests.add('${req.method} ${req.url.path}');
      return switch ('${req.method} ${req.url.path}') {
        'GET /trees/5' => http.Response(jsonEncode(_tree(5, adopters: 3)), 200),
        'DELETE /trees/5/adopt' => http.Response('', 204),
        'POST /trees/7/adopt' => http.Response(
          jsonEncode({'tree': _tree(7, adopters: 1)}),
          201,
        ),
        'GET /trees/7' => http.Response(jsonEncode(_tree(7)), 200),
        _ => http.Response('<p>Not found</p>', 404),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));

    // Logged in with tree 5 adopted on the backend.
    await store.syncAdoption(5);
    expect(store.adoptedTreeId, 'T-5');
    expect(store.adoptedTree!.communitySize, 3);

    // Another tree can't be adopted until you leave yours.
    await store.syncAdoption(7);
    store.adoptedTreeId = 'T-5';
    await expectLater(store.adopt('T-7'), throwsStateError);
    expect(requests, isNot(contains('POST /trees/7/adopt')));

    await store.leave();
    expect(store.adoptedTreeId, isNull);
    await store.adopt('T-7');
    expect(store.adoptedTreeId, 'T-7');
    expect(store.tree('T-7').communitySize, 1);
    expect(
      requests,
      containsAllInOrder(['DELETE /trees/5/adopt', 'POST /trees/7/adopt']),
    );
  });

  test('a backend 409 leaves the local adoption unchanged', () async {
    final client = MockClient((req) async {
      if (req.method == 'GET') {
        return http.Response(jsonEncode(_tree(7)), 200);
      }
      return http.Response(
        '<p>You already adopted tree 5; un-adopt it first</p>',
        409,
      );
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await store.syncAdoption(7);
    store.adoptedTreeId = null;

    await expectLater(
      store.adopt('T-7'),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'statusCode', 409),
      ),
    );
    expect(store.adoptedTreeId, isNull);
  });
}
