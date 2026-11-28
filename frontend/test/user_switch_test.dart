import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/auth.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/main.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A small fake backend: admin and alice both adopted tree 5; admin wrote
/// 4 messages there, which alice hasn't read yet.
http.Client fakeBackend(List<String> log) => MockClient((req) async {
  final who = switch (req.headers['Authorization']) {
    'Bearer t-admin' => 'admin',
    'Bearer t-alice' => 'alice',
    _ => null,
  };
  log.add('$who ${req.method} ${req.url.path}');
  Map<String, dynamic> user(String name, int id) => {
    'id': id,
    'username': name,
    'adopted_tree_id': 5,
  };
  switch (req.url.path) {
    case '/auth/login':
      final name = (jsonDecode(req.body) as Map)['username'] as String;
      return http.Response(
        jsonEncode({
          'token': 't-$name',
          'user': user(name, name == 'admin' ? 1 : 2),
        }),
        200,
      );
    case '/trees/5':
      return http.Response(
        jsonEncode({'id': 5, 'latitude': 48.1, 'longitude': 11.5}),
        200,
      );
    case '/trees/5/messages':
      return http.Response(
        jsonEncode([
          for (var i = 4; i > 0; i--)
            {
              'id': i,
              'tree_id': 5,
              'author_id': 1,
              'author_username': 'admin',
              'content': 'Hi $i',
              'created_at': '2026-11-28T16:5$i:00Z',
            },
        ]),
        200,
      );
    case '/notifications/unread-count':
      return http.Response(
        jsonEncode({'unread_count': who == 'alice' ? 4 : 0}),
        200,
      );
  }
  return http.Response(jsonEncode([]), 200);
});

void main() {
  test(
    'switching from admin to alice shows alice her unread messages',
    () async {
      final log = <String>[];
      final api = ApiClient(client: fakeBackend(log));
      final auth = AuthStore(api: api, persist: false);
      final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
      connectAuth(auth, store);

      await auth.login('admin', 'pw');
      await pumpEventQueue();
      final tree = store.adoptedTreeId!;
      expect(store.newWallCount(tree), 0, reason: 'admin wrote them');

      await auth.signOut();
      await pumpEventQueue();
      await auth.login('alice', 'pw');
      await pumpEventQueue();

      expect(store.adoptedTreeId, tree);
      expect(
        log,
        contains('alice GET /notifications/unread-count'),
        reason: log.join('\n'),
      );
      expect(store.newWallCount(tree), 4, reason: log.join('\n'));
      expect(store.envelopesFor(tree), 2);
    },
  );

  test('what admin saw on a wall does not count as seen for alice', () async {
    final api = ApiClient(client: fakeBackend([]));
    final auth = AuthStore(api: api, persist: false);
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    connectAuth(auth, store);

    await auth.login('admin', 'pw');
    await pumpEventQueue();
    final tree = store.adoptedTreeId!;
    await store.loadWall(tree);
    store.markWallSeen(tree); // admin had the wall open

    await auth.signOut();
    await pumpEventQueue();
    await store.leave(); // alice looks at the tree without the server's count
    await auth.login('alice', 'pw');
    await pumpEventQueue();
    await store.leave();
    await store.loadWall(tree);
    expect(store.newWallCount(tree), 4);
  });
}
