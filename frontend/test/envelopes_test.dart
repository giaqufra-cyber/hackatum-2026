import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _message(int id) => {
  'id': id,
  'tree_id': 5,
  'author_id': 2,
  'author_username': 'bob',
  'content': 'Hi $id',
  'created_at': '2026-11-28T12:00:00Z',
};

void main() {
  test('unread messages hang as up to three envelopes on the trunk', () async {
    var messages = 0;
    final requests = <Uri>[];
    final client = MockClient((req) async {
      requests.add(req.url);
      return switch (req.url.path) {
        '/trees/5' => http.Response(
          jsonEncode({'id': 5, 'latitude': 48.1, 'longitude': 11.5}),
          200,
        ),
        '/trees/5/messages' => http.Response(
          jsonEncode([for (var i = messages; i > 0; i--) _message(i)]),
          200,
        ),
        _ => http.Response.bytes(Uint8List(4), 200),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await store.syncAdoption(5);
    final id = store.adoptedTreeId!;

    final expected = {0: 0, 1: 1, 2: 1, 3: 2, 5: 2, 6: 3, 20: 3};
    for (final MapEntry(key: unread, value: envelopes) in expected.entries) {
      messages = unread;
      await store.loadWall(id);
      expect(store.envelopesFor(id), envelopes, reason: '$unread unread');
    }
    // Reading the wall takes them down again.
    store.markWallSeen(id);
    expect(store.envelopesFor(id), 0);

    await api.treeModel(5, envelopes: 2);
    expect(requests.last.queryParameters, {'envelopes': '2'});
    await api.treeModel(5);
    expect(requests.last.query, isEmpty);
  });

  test('a kept model is only downloaded again when it changed', () async {
    final sent = <String?>[];
    var current = 'v1';
    final client = MockClient((req) async {
      sent.add(req.headers['If-None-Match']);
      if (req.headers['If-None-Match'] == current) {
        return http.Response('', 304);
      }
      return http.Response.bytes(
        Uint8List.fromList([1, 2, 3]),
        200,
        headers: {'etag': current},
      );
    });
    final api = ApiClient(client: client)..token = 'secret';

    final first = await api.treeModelIfChanged(5, envelopes: 1);
    expect(first.bytes, [1, 2, 3]);
    expect(first.etag, 'v1');
    final same = await api.treeModelIfChanged(5, envelopes: 1, etag: 'v1');
    expect((same.bytes, same.etag), (null, 'v1'));
    current = 'v2'; // e.g. the backend fixed how envelopes look
    final changed = await api.treeModelIfChanged(5, envelopes: 1, etag: 'v1');
    expect(changed.etag, 'v2');
    expect(changed.bytes, isNotNull);
    expect(sent, [null, 'v1', 'v1']);
  });

  test('the adopted tree shows its unread messages wherever you are', () async {
    var unread = 4;
    final reads = <Uri>[];
    final client = MockClient((req) async {
      switch (req.url.path) {
        case '/trees/5':
          return http.Response(
            jsonEncode({'id': 5, 'latitude': 48.1, 'longitude': 11.5}),
            200,
          );
        case '/trees/5/messages':
          return http.Response(
            jsonEncode([for (var i = 4; i > 0; i--) _message(i)]),
            200,
          );
        case '/notifications/unread-count':
          expect(req.url.queryParameters, {
            'tree_id': '5',
            'type': 'new_message',
          });
          return http.Response(jsonEncode({'unread_count': unread}), 200);
        case '/notifications/read-all':
          reads.add(req.url);
          unread = 0;
          return http.Response(jsonEncode({'updated_count': 4}), 200);
      }
      return http.Response('', 404);
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await store.syncAdoption(5); // you are far away from tree 5
    await store.checkAdoptedTreeMessages();
    await pumpEventQueue();
    final id = store.adoptedTreeId!;
    expect(store.inReach(store.tree(id)), isFalse);
    expect(store.newWallCount(id), 4);
    expect(store.envelopesFor(id), 2);
    expect(store.wallFor(id), hasLength(4)); // loaded for the wall

    // Opening the wall marks them read on the backend.
    store.markWallSeen(id);
    expect(store.newWallCount(id), 0);
    await pumpEventQueue();
    expect(reads.single.queryParameters, {
      'tree_id': '5',
      'type': 'new_message',
    });

    // A fresh app start asks the backend again: still read.
    final restarted = RatschStore(
      simulateGps: false,
      remote: DataTreeStore(api),
    );
    await restarted.syncAdoption(5);
    await restarted.checkAdoptedTreeMessages();
    await pumpEventQueue();
    expect(restarted.newWallCount(restarted.adoptedTreeId!), 0);
  });
}
