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

/// Messages are left and read only standing at the tree.
void main() {
  testWidgets('away from the tree the wall asks you to walk there; at the '
      'tree you write and read', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const tree = LatLon(48.149, 11.569);
    final client = MockClient((req) async {
      final key = '${req.method} ${req.url.path}';
      if (key == 'POST /auth/login') {
        return http.Response(
          jsonEncode({
            'token': 'secret',
            'user': {'id': 1, 'username': 'alice', 'adopted_tree_id': 5},
          }),
          200,
        );
      }
      if (key == 'GET /trees/5') {
        return http.Response(
          jsonEncode({
            'id': 5,
            'latitude': tree.lat,
            'longitude': tree.lon,
            'adopter_count': 2,
          }),
          200,
        );
      }
      if (key == 'GET /trees/5/messages') {
        // Like the backend: the text only comes at the tree
        final q = req.url.queryParameters;
        final here =
            haversineM(
              double.parse(q['lat']!),
              double.parse(q['lon']!),
              tree.lat,
              tree.lon,
            ) <=
            35;
        return http.Response(
          jsonEncode([
            {
              'id': 1,
              'tree_id': 5,
              'author_id': 2,
              'author_username': 'bob',
              'recipient_id': 1,
              'recipient_username': 'alice',
              'content': here ? 'Hi alice' : null,
              if (!here) 'locked': true,
              'created_at': '2026-11-28T09:00:00Z',
            },
          ]),
          200,
        );
      }
      return http.Response('[]', 200);
    });
    final api = ApiClient(client: client);
    final auth = AuthStore(api: api, persist: false);
    await tester.runAsync(() => auth.login('alice', 'pw'));
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await tester.runAsync(() => store.syncAdoption(5));
    final t = store.adoptedTree!;
    store.moveUser(const LatLon(48.152, 11.569)); // about 330 m away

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

    // Away: no composer, and the message for you stays sealed
    expect(find.textContaining('Walk to ${t.name}'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('walk to the tree to read it'), findsOneWidget);
    await tester.tap(find.text('bob left you a message'));
    await tester.pump();
    expect(find.text('Hi alice'), findsNothing);
    expect(find.textContaining('to read it'), findsWidgets);

    // At the tree: you can write, and opening fetches the message's text
    store.moveUser(tree);
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.textContaining('tap to read'), findsOneWidget);
    await tester.tap(find.text('bob left you a message'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('Hi alice'), findsOneWidget);
  });
}
