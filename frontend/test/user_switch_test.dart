import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/auth.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/main.dart';
import 'package:frontend/widgets/tree_chat.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A small fake backend: admin and alice both adopted tree 5; admin wrote
/// 4 messages there, which alice hasn't read yet.
http.Client fakeBackend(List<String> log, {Future<void>? delayAdminWall}) =>
    MockClient((req) async {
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
          if (who == 'admin') await delayAdminWall;
          return http.Response(
            jsonEncode([
              for (var i = 4; i > 0; i--)
                {
                  'id': i,
                  'tree_id': 5,
                  'author_id': 1,
                  'author_username': 'admin',
                  'recipient_id': 2, // for alice
                  'recipient_username': 'alice',
                  'content': 'Hi $i',
                  'created_at': '2026-11-28T16:5$i:00Z',
                },
            ]),
            200,
          );
        case '/trees/5/gifts':
          return http.Response(
            jsonEncode([
              {
                'id': 1,
                'tree_id': 5,
                'tier': 'words',
                'note': 'Servus!',
                'author_username': 'admin',
                'anonymous': false,
                'mine': who == 'admin',
                'pinned': true,
                'read': false,
                'has_photo': false,
                'created_at': '2026-11-28T10:00:00Z',
                'claim': null,
              },
            ]),
            200,
          );
        case '/notifications/unread-count':
          return http.Response(
            jsonEncode({
              'unread_count': who == 'alice' ? 4 : 0,
              'unread_personal_count': who == 'alice' ? 4 : 0,
            }),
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
      expect(store.unreadPersonalMessages(tree), 0);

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
      expect(store.envelopesFor(tree).personal, 2);
      expect(store.unreadPersonalMessages(tree), 4);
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
    expect(store.wallFor(tree), isEmpty);
    expect(store.unreadPersonalMessages(tree), 0);
    await store.leave(); // alice looks at the tree without the server's count
    await auth.login('alice', 'pw');
    await pumpEventQueue();
    await store.leave();
    await store.loadWall(tree);
    expect(store.newWallCount(tree), 4);
  });

  test('a new user starts fresh: chats, gifts and messages are loaded again '
      'for them, and each tree keeps its own chat', () async {
    final log = <String>[];
    final api = ApiClient(client: fakeBackend(log));
    final auth = AuthStore(api: api, persist: false);
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    connectAuth(auth, store);

    await auth.login('admin', 'pw');
    await pumpEventQueue();
    final tree = store.tree(store.adoptedTreeId!);
    final adminChat = TreeChat.of(tree)
      ..lines.add((fromTree: false, text: 'I am admin'));
    // Another tree has its own chat
    final other = TreeChat.of(store.demoTree);
    expect(other, isNot(same(adminChat)));
    expect(other.lines.map((l) => l.text), isNot(contains('I am admin')));
    await store.loadGifts(tree.id);
    expect(store.notesFor(tree.id).single.author, 'You'); // admin wrote it

    await auth.signOut();
    await pumpEventQueue();
    await auth.login('alice', 'pw');
    await pumpEventQueue();

    final aliceChat = TreeChat.of(tree);
    expect(aliceChat, isNot(same(adminChat)));
    expect(aliceChat.lines, hasLength(1)); // just the greeting
    expect(store.giftsFor(tree.id), isEmpty); // admin's copy is gone…
    store.notesFor(tree.id); // …and loaded again for alice
    await pumpEventQueue();
    expect(log, contains('alice GET /trees/5/gifts'));
    expect(store.notesFor(tree.id).single.author, 'admin');
  });

  test(
    'an answer that arrives after someone else signed in is dropped',
    () async {
      final gate = Completer<void>();
      final backend = fakeBackend([]);
      final api = ApiClient(
        client: MockClient((req) async {
          if (req.url.path == '/trees/5/gifts') await gate.future;
          final res = await backend.get(req.url, headers: req.headers);
          return http.Response(res.body, res.statusCode);
        }),
      )..token = 't-admin';
      final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
      await store.syncAdoption(5);
      final tree = store.adoptedTreeId!;
      final loading = store.loadGifts(tree); // asked for admin…
      store.forgetUser(); // …but alice signed in meanwhile
      gate.complete();
      await loading;
      expect(store.giftsFor(tree), isEmpty);
    },
  );

  test('a wall response from the previous account is discarded', () async {
    final release = Completer<void>();
    final api = ApiClient(
      client: fakeBackend([], delayAdminWall: release.future),
    );
    final auth = AuthStore(api: api, persist: false);
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    connectAuth(auth, store);

    await auth.login('admin', 'pw');
    await pumpEventQueue();
    final tree = store.adoptedTreeId!;
    final delayedWall = store.loadWall(tree);
    await auth.signOut();
    release.complete();
    await delayedWall;

    expect(store.wallFor(tree), isEmpty);
  });
}
