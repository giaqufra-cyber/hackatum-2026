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
  'adopter_count': 2,
};

/// A message between alice (user 1) and bob (user 2).
Map<String, dynamic> _message(int id, String content, {int authorId = 1}) => {
  'id': id,
  'tree_id': 5,
  'author_id': authorId,
  'author_username': authorId == 1 ? 'alice' : 'bob',
  'recipient_id': authorId == 1 ? 2 : 1,
  'recipient_username': authorId == 1 ? 'bob' : 'alice',
  'content': content,
  'created_at': '2026-11-28T09:0$id:00Z',
};

void main() {
  test('adopters leave messages for each other at the tree', () async {
    final requests = <String>[];
    Map<String, dynamic>? posted;
    final client = MockClient((req) async {
      final key = '${req.method} ${req.url.path}';
      requests.add(key);
      return switch (key) {
        'GET /trees/5' => http.Response(jsonEncode(_tree(5)), 200),
        'GET /trees/5/messages' => http.Response(
          jsonEncode([_message(1, 'Hi alice', authorId: 2)]),
          200,
        ),
        'POST /trees/5/messages' => () {
          posted = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(_message(2, posted!['content'] as String)),
            201,
          );
        }(),
        'DELETE /messages/2' => http.Response('', 204),
        _ => http.Response('<p>Not found</p>', 404),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));

    // Not adopted: no messages can be left.
    await store.syncAdoption(5);
    store.adoptedTreeId = null;
    final t = store.tree('T-5');
    expect(store.hasRemoteWall(t), isTrue);
    expect(store.canPostOnWall(t), isFalse);
    await expectLater(
      store.postToWall(t.id, 'Hello', recipientId: 2),
      throwsStateError,
    );
    expect(requests, isNot(contains('POST /trees/5/messages')));

    // Adopted, but away from the tree: nothing is sent
    store.adoptedTreeId = t.id;
    store.moveUser(const LatLon(48.16, 11.58));
    await expectLater(
      store.postToWall(t.id, 'Hello', recipientId: 2),
      throwsStateError,
    );
    expect(requests, isNot(contains('POST /trees/5/messages')));

    // At the tree: the message goes to the backend for bob (with where you
    // are) and shows up first.
    store.moveUser(LatLon(t.lat, t.lon));
    await store.loadWall(t.id);
    final post = await store.postToWall(t.id, '  Hello  ', recipientId: 2);
    expect(posted, {
      'content': 'Hello',
      'recipient_id': 2,
      'lat': t.lat,
      'lon': t.lon,
    });
    expect(post.backendId, 2);
    expect(post.recipient, 'bob');
    expect(store.wallFor(t.id).map((p) => p.text), ['Hello', 'Hi alice']);

    await store.deleteWallPost(post);
    expect(store.wallFor(t.id).map((p) => p.text), ['Hi alice']);
    expect(requests, contains('DELETE /messages/2'));
  });

  test('reading lets a message go', () async {
    final client = MockClient((req) async {
      return switch ('${req.method} ${req.url.path}') {
        'GET /trees/5' => http.Response(jsonEncode(_tree(5)), 200),
        'GET /trees/5/messages' => http.Response(
          jsonEncode([
            _message(2, 'Later', authorId: 2),
            _message(1, 'Read me', authorId: 2),
          ]),
          200,
        ),
        'POST /messages/1/read' => http.Response('', 204),
        _ => http.Response('<p>Not found</p>', 404),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await store.syncAdoption(5);
    final t = store.tree('T-5');
    await store.loadWall(t.id);

    final readMe = store.wallFor(t.id).firstWhere((p) => p.text == 'Read me');
    await store.readWallPost(readMe);
    expect(store.wallFor(t.id).map((p) => p.text), ['Later']);
  });

  test('notes are read once unless pinned', () async {
    Map<String, dynamic> note(int id, {bool pinned = false, String? text}) => {
      'id': id,
      'tree_id': 5,
      'tier': 'words',
      'author_username': 'bob',
      'anonymous': false,
      'mine': false,
      'note': text,
      'pinned': pinned,
      'created_at': '2026-11-28T09:0$id:00Z',
    };
    final client = MockClient((req) async {
      return switch ('${req.method} ${req.url.path}') {
        'GET /trees/5' => http.Response(jsonEncode(_tree(5)), 200),
        'GET /trees/5/gifts' => http.Response(
          jsonEncode([note(2, pinned: true, text: 'Stays'), note(1)]),
          200,
        ),
        'POST /gifts/1/read' => http.Response(
          jsonEncode(note(1, text: 'Once')),
          200,
        ),
        'POST /gifts/2/read' => http.Response(
          jsonEncode(note(2, pinned: true, text: 'Stays')),
          200,
        ),
        _ => http.Response('<p>Not found</p>', 404),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await store.syncAdoption(5);
    final t = store.tree('T-5');
    await store.loadGifts(t.id);

    final notes = store.notesFor(t.id);
    expect(notes.map((g) => g.noteOpen), [true, false]);
    // Sealed until read; reading takes it off the tree.
    expect(notes.last.note, isEmpty);
    expect(await store.readNote(notes.last), 'Once');
    expect(store.notesFor(t.id).map((g) => g.note), ['Stays']);
    // A pinned note stays.
    expect(await store.readNote(store.notesFor(t.id).single), 'Stays');
    expect(store.notesFor(t.id), hasLength(1));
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
      store.postToWall('T-5', 'Hello', recipientId: 2),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'statusCode', 403),
      ),
    );
    expect(store.wallFor('T-5'), isEmpty);
  });

  test('new messages are found while you stand at the tree', () async {
    final server = [_message(1, 'Hi alice', authorId: 2)];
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
    expect(
      [for (final q in queries) Uri.splitQueryString(q)['after_id']],
      [null, '1', '1'],
    );
    // …each time saying where you are (messages for you are read there)
    expect(
      queries.every((q) => Uri.splitQueryString(q)['lat'] == '${t.lat}'),
      isTrue,
    );
    expect(store.newWallCount(t.id), 1);
    expect(store.wallFor(t.id).map((p) => p.text), ['Second', 'Hi alice']);

    // Your own message doesn't count as new.
    store.markWallSeen(t.id);
    await store.postToWall(t.id, 'Mine', recipientId: 2);
    expect(store.newWallCount(t.id), 0);
  });
}
