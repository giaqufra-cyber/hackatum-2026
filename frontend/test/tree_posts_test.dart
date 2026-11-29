import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/auth.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/geo.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/screens/message_wall_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The tree's own suggestions: green envelopes on the wall and the trunk.
void main() {
  testWidgets('the tree\'s suggestion is a green envelope, read at the tree', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const tree = LatLon(48.149, 11.569);
    const idea =
        'I think some of you might enjoy a picnic. Maybe you could meet up '
        'on Sunday?';
    var read = false;
    final client = MockClient((req) async {
      final key = '${req.method} ${req.url.path}';
      Map<String, dynamic> post({required bool here}) => {
        'id': 3,
        'tree_id': 5,
        'activity': 'a picnic',
        'content': here ? idea : null,
        if (!here) 'locked': true,
        'read': read,
        'created_at': '2026-11-28T09:00:00Z',
      };
      bool hereOf(Map<String, String> q) =>
          q['lat'] != null &&
          haversineM(
                double.parse(q['lat']!),
                double.parse(q['lon']!),
                tree.lat,
                tree.lon,
              ) <=
              35;
      return switch (key) {
        'POST /auth/login' => http.Response(
          jsonEncode({
            'token': 'secret',
            'user': {'id': 1, 'username': 'Alice', 'adopted_tree_id': 5},
          }),
          200,
        ),
        'GET /trees/5' => http.Response(
          jsonEncode({'id': 5, 'latitude': tree.lat, 'longitude': tree.lon}),
          200,
        ),
        'GET /trees/5/posts' => http.Response(
          jsonEncode([post(here: hereOf(req.url.queryParameters))]),
          200,
        ),
        'POST /tree-posts/3/read' => () {
          read = true;
          return http.Response(jsonEncode(post(here: true)), 200);
        }(),
        _ => http.Response('[]', 200),
      };
    });
    final api = ApiClient(client: client);
    final auth = AuthStore(api: api, persist: false);
    await tester.runAsync(() => auth.login('alice', 'pw'));
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await tester.runAsync(() => store.syncAdoption(5));
    final t = store.adoptedTree!;
    store.moveUser(const LatLon(48.152, 11.569)); // away

    await tester.pumpWidget(
      AuthScope(
        auth: auth,
        child: RatschScope(
          store: store,
          child: MaterialApp(
            home: Scaffold(body: MessageWallScreen(treeId: t.id)),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    // One green envelope on the trunk while it's unread
    expect(store.envelopesFor(t.id).tree, 1);
    expect(find.text('${t.name} has an idea for you all'), findsOneWidget);
    expect(find.textContaining('walk to the tree to read it'), findsOneWidget);
    await tester.tap(find.text('${t.name} has an idea for you all'));
    await tester.pump();
    expect(find.text(idea), findsNothing);

    // At the tree it opens
    store.moveUser(tree);
    await tester.pump();
    await tester.tap(find.text('${t.name} has an idea for you all'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(Dialog), matching: find.text(idea)),
      findsOneWidget,
    );
    expect(read, isTrue);
    expect(store.envelopesFor(t.id).tree, 0);
  });
}
