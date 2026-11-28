import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/auth.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/screens/message_wall_screen.dart';
import 'package:frontend/screens/tree_profile_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Bob's adopted tree 5 remembers that alice lost her job, and that carol
/// passed an exam.
Map<String, dynamic> memory(
  int id,
  int userId,
  String name,
  String summary,
  String mood,
) => {
  'id': id,
  'tree_id': 5,
  'user_id': userId,
  'username': name,
  'summary': summary,
  'mood': mood,
  'profile_picture_path': null,
  'created_at': '2026-11-28T15:00:00Z',
};

void main() {
  testWidgets('the tree suggests writing to a neighbour, then opens the '
      'message for them', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final nudges = [
      memory(9, 2, 'alice', 'job lost', 'negative'),
      memory(10, 3, 'carol', 'passed exam', 'positive'),
    ];
    final sent = <Map<String, dynamic>>[];
    final dismissed = <String>[];
    final client = MockClient((req) async {
      final path = req.url.path;
      if (path == '/trees/5') {
        return http.Response(
          jsonEncode({
            'id': 5,
            'latitude': 48.149,
            'longitude': 11.569,
            'type': 'Tilia cordata',
          }),
          200,
        );
      }
      if (path == '/trees/5/nudges') {
        return http.Response(jsonEncode(nudges), 200);
      }
      if (path.startsWith('/nudges/')) {
        dismissed.add(path);
        nudges.removeWhere((n) => path == '/nudges/${n['id']}/dismiss');
        return http.Response('', 204);
      }
      if (path == '/trees/5/messages' && req.method == 'POST') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        sent.add(body);
        // Writing to her answers the suggestion
        nudges.removeWhere((n) => n['user_id'] == body['recipient_id']);
        return http.Response(
          jsonEncode({
            'id': 1,
            'tree_id': 5,
            'author_id': 1,
            'author_username': 'bob',
            'recipient_id': body['recipient_id'],
            'recipient_username': 'alice',
            'content': body['content'],
            'created_at': '2026-11-28T16:00:00Z',
          }),
          201,
        );
      }
      if (path == '/trees/5/messages') return http.Response('[]', 200);
      return http.Response('', 404);
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await tester.runAsync(() => store.syncAdoption(5));
    final tree = store.adoptedTree!;
    final auth = AuthStore(api: api, persist: false);

    await tester.pumpWidget(
      AuthScope(
        auth: auth,
        child: RatschScope(
          store: store,
          child: MaterialApp(
            home: Scaffold(body: TreeProfileScreen(treeId: tree.id)),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(seconds: 2)); // the chat fades in
    await tester.pump(const Duration(milliseconds: 400)); // …and pops in

    // One of them, picked at random, in the tree's speech bubble
    final first = find.text('Write to alice').evaluate().isNotEmpty
        ? (name: 'alice', id: 2, other: 'carol', otherMemory: 10)
        : (name: 'carol', id: 3, other: 'alice', otherMemory: 9);
    expect(
      find.textContaining(
        first.name == 'alice'
            ? 'alice is having a rough time'
            : 'carol has good news',
      ),
      findsOneWidget,
    );
    // It sticks with that one while it waits for an answer
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Write to ${first.name}'), findsOneWidget);

    await tester.tap(find.text('Write to ${first.name}'));
    await tester.pumpAndSettle();
    expect(find.byType(MessageWallScreen), findsOneWidget);
    expect(find.text('For ${first.name}'), findsOneWidget); // already chosen
    expect(
      find.text(
        first.name == 'alice'
            ? 'A few kind words for alice…'
            : 'Congratulate carol…',
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'Thinking of you!');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(sent.single['recipient_id'], first.id);
    expect(sent.single['content'], 'Thinking of you!');

    // Back at the tree, it suggests the other one
    Navigator.of(tester.element(find.byType(MessageWallScreen))).pop();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('Write to ${first.name}'), findsNothing);
    expect(find.text('Write to ${first.other}'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 400)); // pops in
    await tester.tap(find.text('Not now'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(dismissed, ['/nudges/${first.otherMemory}/dismiss']);
    expect(find.text('Write to ${first.other}'), findsNothing);
  });

  testWidgets('asked whether anyone could use kind words, the tree names a '
      'neighbour and offers to write to them', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = MockClient((req) async {
      switch (req.url.path) {
        case '/trees/5':
          return http.Response(
            jsonEncode({'id': 5, 'latitude': 48.149, 'longitude': 11.569}),
            200,
          );
        case '/trees/5/nudges':
          return http.Response(
            jsonEncode([memory(9, 1, 'admin', 'job lost', 'negative')]),
            200,
          );
        case '/trees/5/chat':
          return http.Response(
            jsonEncode({
              'reply': 'admin could really use a kind word today.',
              'refused': false,
            }),
            200,
          );
      }
      return http.Response('[]', 200);
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await tester.runAsync(() => store.syncAdoption(5));
    final tree = store.adoptedTree!;
    await tester.pumpWidget(
      AuthScope(
        auth: AuthStore(api: api, persist: false),
        child: RatschScope(
          store: store,
          child: MaterialApp(
            home: Scaffold(body: TreeProfileScreen(treeId: tree.id)),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Write to admin'), findsOneWidget); // its own suggestion

    await tester.enterText(find.byType(TextField), 'Anyone need cheering up?');
    await tester.tap(find.byTooltip('Send'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400)); // old bubble gone
    expect(
      find.text('admin could really use a kind word today.'),
      findsOneWidget,
    );
    expect(find.text('Write to admin'), findsOneWidget); // under its answer
  });
}
