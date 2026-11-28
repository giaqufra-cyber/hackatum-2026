import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/geo.dart';
import 'package:frontend/data/store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _tree(int id) => {
  'id': id,
  'latitude': 48.149,
  'longitude': 11.569,
  'type': 'Tilia cordata',
  'adopter_count': 1,
};

Map<String, dynamic> _message(int id, String content, {int authorId = 1}) => {
  'id': id,
  'tree_id': 5,
  'author_id': authorId,
  'author_username': authorId == 1 ? 'alice' : 'bob',
  'content': content,
  'created_at': '2026-11-28T09:0$id:00Z',
};

void main() {
  test('adopters write on a backend tree wall', () async {
    final requests = <String>[];
    final client = MockClient((req) async {
      final key = '${req.method} ${req.url.path}';
      requests.add(key);
      return switch (key) {
        'GET /trees/5' => http.Response(jsonEncode(_tree(5)), 200),
        'GET /trees/5/messages' => http.Response(
          jsonEncode([_message(1, 'Hi tree', authorId: 2)]),
          200,
        ),
        'POST /trees/5/messages' => http.Response(
          jsonEncode(
            _message(2, (jsonDecode(req.body) as Map)['content'] as String),
          ),
          201,
        ),
        'DELETE /messages/2' => http.Response('', 204),
        _ => http.Response('<p>Not found</p>', 404),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));

    // Not adopted yet: reading works, writing doesn't reach the backend.
    await store.syncAdoption(5);
    store.adoptedTreeId = null;
    final t = store.tree('T-5');
    expect(store.hasRemoteWall(t), isTrue);
    expect(store.canPostOnWall(t), isFalse);
    await store.loadWall(t.id);
    expect(store.wallFor(t.id).map((p) => p.text), ['Hi tree']);
    await expectLater(store.postToWall(t.id, 'Hello'), throwsStateError);
    expect(requests, isNot(contains('POST /trees/5/messages')));

    // Adopted: the message goes to the backend and shows up first.
    store.adoptedTreeId = t.id;
    final post = await store.postToWall(t.id, '  Hello  ');
    expect(post.backendId, 2);
    expect(post.authorId, 1);
    expect(store.wallFor(t.id).map((p) => p.text), ['Hello', 'Hi tree']);

    await store.deleteWallPost(post);
    expect(store.wallFor(t.id).map((p) => p.text), ['Hi tree']);
    expect(requests, contains('DELETE /messages/2'));
  });

  test('a backend 403 is passed on to the screen', () async {
    final client = MockClient((req) async {
      return switch ('${req.method} ${req.url.path}') {
        'GET /trees/5' => http.Response(jsonEncode(_tree(5)), 200),
        'POST /trees/5/messages' => http.Response(
          '<p>Only people who adopted this tree can leave a message</p>',
          403,
        ),
        _ => http.Response('<p>Not found</p>', 404),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await store.syncAdoption(5);

    await expectLater(
      store.postToWall('T-5', 'Hello'),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'statusCode', 403),
      ),
    );
    expect(store.wallFor('T-5'), isEmpty);
  });

  test('new messages are found while you stand at the tree', () async {
    final server = [_message(1, 'Hi tree', authorId: 2)];
    final queries = <String>[];
    final client = MockClient((req) async {
      final key = '${req.method} ${req.url.path}';
      if (key == 'GET /trees/5/messages') queries.add(req.url.query);
      return switch (key) {
        'GET /trees/5' => http.Response(jsonEncode(_tree(5)), 200),
        'GET /trees/5/messages' => http.Response(
          jsonEncode([
            for (final m in server.reversed)
              if ((m['id'] as int) >
                  int.parse(req.url.queryParameters['after_id'] ?? '0'))
                m,
          ]),
          200,
        ),
        'POST /trees/5/messages' => http.Response(
          jsonEncode(
            _message(9, (jsonDecode(req.body) as Map)['content'] as String),
          ),
          201,
        ),
        _ => http.Response('<p>Not found</p>', 404),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await store.syncAdoption(5);
    final t = store.tree('T-5');

    // Far away: nothing is checked.
    store.moveUser(const LatLon(48.16, 11.58));
    expect(await store.checkNearbyWalls(), 0);
    expect(queries, isEmpty);

    // At the tree: the first check loads the whole wall.
    store.moveUser(LatLon(t.lat, t.lon));
    expect(store.treesInReach, [t]);
    expect(await store.checkNearbyWalls(), 1);
    expect(store.newWallCount(t.id), 1);
    store.markWallSeen(t.id);
    expect(store.newWallCount(t.id), 0);

    // Later checks only ask for newer messages.
    expect(await store.checkNearbyWalls(), 0);
    server.add(_message(2, 'Second', authorId: 2));
    expect(await store.checkNearbyWalls(), 1);
    expect(queries, ['', 'after_id=1', 'after_id=1']);
    expect(store.newWallCount(t.id), 1);
    expect(store.wallFor(t.id).map((p) => p.text), ['Second', 'Hi tree']);

    // Your own post doesn't count as new.
    store.markWallSeen(t.id);
    await store.postToWall(t.id, 'Mine');
    expect(store.newWallCount(t.id), 0);
  });
}
