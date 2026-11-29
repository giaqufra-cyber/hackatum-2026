import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/auth.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/geo.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/screens/tree_profile_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _message(int id) => {
  'id': id,
  'tree_id': 5,
  'author_id': 2,
  'author_username': 'bob',
  'recipient_id': 1, // for you
  'recipient_username': 'alice',
  'content': 'Hi $id',
  'created_at': '2026-11-28T12:00:00Z',
};

void main() {
  testWidgets('My tree shows personal unread messages after alert delivery', (
    tester,
  ) async {
    var unread = 2;
    Completer<void>? deferCount;
    final api = ApiClient(
      client: MockClient((request) async {
        if (request.url.path == '/messages/2/read') {
          unread--;
          return http.Response('', 204);
        }
        if (request.url.path == '/notifications/unread-count') {
          final count = unread;
          final deferred = deferCount;
          deferCount = null;
          await deferred?.future;
          return http.Response(
            jsonEncode({'unread_count': 0, 'unread_personal_count': count}),
            200,
          );
        }
        return switch (request.url.path) {
          '/trees/5' => http.Response(
            '{"id":5,"latitude":48.1,"longitude":11.5}',
            200,
          ),
          '/trees/5/messages' => http.Response(
            jsonEncode([for (var i = 1; i <= unread; i++) _message(i)]),
            200,
          ),
          '/trees/5/gifts' => http.Response('[]', 200),
          '/trees/5/adopters' => http.Response('[]', 200),
          _ => http.Response('', 404),
        };
      }),
    )..token = 'demo';
    final store = RatschStore(remote: DataTreeStore(api));
    final auth = AuthStore(api: api, persist: false)..continueAsGuest();
    await store.syncAdoption(5);
    await store.checkAdoptedTreeMessages();
    final treeId = store.adoptedTreeId!;
    await tester.pumpWidget(
      AuthScope(
        auth: auth,
        child: RatschScope(
          store: store,
          child: MaterialApp(
            home: Scaffold(body: TreeProfileScreen(treeId: treeId)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final badgeFinder = find.ancestor(
      of: find.byIcon(Icons.forum_outlined),
      matching: find.byType(Badge),
    );
    expect(
      find.descendant(of: badgeFinder, matching: find.text('2')),
      findsOneWidget,
    );

    await store.loadWall(treeId);
    final releaseOldCount = Completer<void>();
    deferCount = releaseOldCount;
    final oldCount = store.checkAdoptedTreeMessages();
    await tester.pump();
    // Reading it needs you at the tree
    final at = store.tree(treeId);
    store.moveUser(LatLon(at.lat, at.lon));
    await store.readWallPost(
      store.wallFor(treeId).firstWhere((post) => post.backendId == 2),
    );
    releaseOldCount.complete();
    await oldCount;
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: badgeFinder, matching: find.text('1')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
    store.dispose();
  });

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
      expect(
        store.envelopesFor(id).personal,
        envelopes,
        reason: '$unread unread',
      );
    }
    // Reading the wall takes them down again.
    store.markWallSeen(id);
    expect(store.envelopesFor(id).personal, 0);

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
    var unseenAlerts = 4;
    var unreadPersonal = 4;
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
          return http.Response(
            jsonEncode({
              'unread_count': unseenAlerts,
              'unread_personal_count': unreadPersonal,
            }),
            200,
          );
        case '/messages/4/read':
          unreadPersonal--;
          return http.Response('', 204);
        case '/notifications/read-all':
          reads.add(req.url);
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
    expect(store.envelopesFor(id).personal, 2);
    expect(store.unreadPersonalMessages(id), 4);
    expect(store.wallFor(id), hasLength(4)); // loaded for the wall

    // Opening the wall clears its local badge without consuming nearby alerts.
    store.markWallSeen(id);
    expect(store.newWallCount(id), 0);
    await pumpEventQueue();
    expect(reads, isEmpty);
    await store.checkAdoptedTreeMessages();
    expect(store.newWallCount(id), 0);
    expect(store.unreadPersonalMessages(id), 4);

    // The backend still has pending alerts after a fresh start.
    final restarted = RatschStore(
      simulateGps: false,
      remote: DataTreeStore(api),
    );
    await restarted.syncAdoption(5);
    await restarted.checkAdoptedTreeMessages();
    await pumpEventQueue();
    expect(restarted.newWallCount(restarted.adoptedTreeId!), 4);

    // Delivering the alert leaves the counter until the recipient opens a message.
    unseenAlerts = 0;
    await store.checkAdoptedTreeMessages();
    expect(store.unreadPersonalMessages(id), 4);
    final at = store.tree(id);
    store.moveUser(LatLon(at.lat, at.lon)); // reading needs you at the tree
    await store.readWallPost(
      store.wallFor(id).firstWhere((post) => post.backendId == 4),
    );
    expect(store.unreadPersonalMessages(id), 3);
  });

  test('notes on the tree hang as cream envelopes, personal messages as red '
      'ones, three at most together', () async {
    var notes = <Map<String, dynamic>>[];
    var messages = 0;
    final requests = <Uri>[];
    Map<String, dynamic> note(int id, {bool mine = false, bool read = false}) =>
        {
          'id': id,
          'tree_id': 5,
          'tier': 'words',
          'note': '',
          'author_username': 'bob',
          'anonymous': false,
          'mine': mine,
          'pinned': read,
          'read': read,
          'has_photo': false,
          'created_at': '2026-11-28T10:00:00Z',
          'claim': null,
        };
    final client = MockClient((req) async {
      requests.add(req.url);
      return switch (req.url.path) {
        '/trees/5' => http.Response(
          jsonEncode({'id': 5, 'latitude': 48.1, 'longitude': 11.5}),
          200,
        ),
        '/trees/5/gifts' => http.Response(jsonEncode(notes), 200),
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
    Future<({int notes, int personal, int tree})> envelopes(
      int unreadNotes,
      int personal,
    ) async {
      notes = [
        for (var i = 1; i <= unreadNotes; i++) note(i),
        note(90, mine: true), // yours: nothing to read
        note(91, read: true), // pinned, read already
      ];
      messages = personal;
      await store.loadGifts(id);
      await store.loadWall(id);
      return store.envelopesFor(id);
    }

    expect(await envelopes(0, 0), (notes: 0, personal: 0, tree: 0));
    expect(await envelopes(2, 0), (notes: 1, personal: 0, tree: 0));
    expect(await envelopes(0, 4), (notes: 0, personal: 2, tree: 0));
    expect(await envelopes(1, 1), (notes: 1, personal: 1, tree: 0));
    // Only 3 fit: each kind keeps at least one, red first
    expect(await envelopes(6, 6), (notes: 1, personal: 2, tree: 0));
    expect(await envelopes(6, 1), (notes: 2, personal: 1, tree: 0));
    expect(await envelopes(1, 6), (notes: 1, personal: 2, tree: 0));

    await api.treeModel(5, envelopes: 1, personal: 2);
    expect(requests.last.queryParameters, {'envelopes': '1', 'personal': '2'});
  });
}
