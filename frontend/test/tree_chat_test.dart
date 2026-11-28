import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/auth.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/screens/tree_profile_screen.dart';
import 'package:frontend/widgets/tree_chat.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('the tree answers the chat bar in its speech bubble', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final chatBodies = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      if (req.url.path == '/trees/5') {
        return http.Response(
          jsonEncode({
            'id': 5,
            'latitude': 48.149,
            'longitude': 11.569,
            'type': 'Tilia cordata',
            'introduction': 'I have shaded this corner since the old tram ran.',
          }),
          200,
        );
      }
      if (req.url.path == '/weather') {
        return http.Response(
          jsonEncode({
            'kind': 'rain',
            'intensity': 0.75,
            'temperature_c': 7.4,
            'wind_speed_kmh': 20.0,
            'is_day': true,
          }),
          200,
        );
      }
      if (req.method == 'DELETE' && req.url.path == '/trees/5/adopt') {
        return http.Response('', 204);
      }
      if (req.url.path == '/trees/5/chat') {
        chatBodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode({'reply': 'I love the rain!', 'refused': false}),
          200,
        );
      }
      return http.Response('', 404);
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
    await tester.pump();
    // It introduces itself under its name.
    expect(
      find.text('I have shaded this corner since the old tram ran.'),
      findsOneWidget,
    );
    // The tree greets you first, in the bubble.
    expect(find.textContaining(tree.name), findsWidgets);

    // The chat only comes in after a moment, so you see the whole tree first.
    await tester.tap(find.byTooltip('Hide chat'), warnIfMissed: false);
    expect(TreeChat.showBubbles.value, isTrue);
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump(const Duration(milliseconds: 300));

    // The chat (bubbles and field) can be hidden and shown again.
    await tester.tap(find.byTooltip('Hide chat'));
    await tester.pump();
    expect(TreeChat.showBubbles.value, isFalse);
    await tester.tap(find.byTooltip('Show chat'));
    await tester.pump();
    expect(TreeChat.showBubbles.value, isTrue);

    await tester.enterText(find.byType(TextField), 'Do you like rain?');
    await tester.tap(find.byTooltip('Send'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('I love the rain!'), findsOneWidget);
    expect(find.text('Do you like rain?'), findsOneWidget);
    final body = chatBodies.single;
    final messages = body['messages'] as List<dynamic>;
    expect(messages.last, {'role': 'user', 'content': 'Do you like rain?'});
    expect((messages.first as Map)['role'], 'tree'); // the greeting
    expect(body['tree_name'], tree.name);
    expect(body['weather'], '7° · Rain'); // from GET /weather

    // In a tab that isn't showing, the chat waits; opening the tab plays the
    // delay again.
    double chatOpacity() => tester
        .widget<AnimatedOpacity>(
          // The outermost one: the delayed fade-in of the whole chat
          find
              .ancestor(
                of: find.byType(TextField),
                matching: find.byType(AnimatedOpacity),
              )
              .last,
        )
        .opacity;
    Future<void> showTab(bool showing) => tester.pumpWidget(
      TickerMode(
        enabled: showing,
        child: AuthScope(
          auth: AuthStore(api: api, persist: false),
          child: RatschScope(
            store: store,
            child: MaterialApp(
              home: Scaffold(body: TreeProfileScreen(treeId: tree.id)),
            ),
          ),
        ),
      ),
    );
    await showTab(false);
    await tester.pump(const Duration(seconds: 2));
    expect(chatOpacity(), 0);
    await showTab(true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(chatOpacity(), 0);
    await tester.pump(const Duration(milliseconds: 300));
    expect(chatOpacity(), 1);

    // Only your adopted tree talks: after leaving it, the chat bar is gone.
    await tester.runAsync(store.leave);
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
  });
}
