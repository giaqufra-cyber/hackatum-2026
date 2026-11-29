import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/auth.dart';
import 'package:frontend/data/geo.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/screens/tree_profile_screen.dart';

void main() {
  testWidgets('away from a tree its actions wait; "Walk there" moves you '
      'there smoothly', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = RatschStore(simulateGps: false);
    final t = store.demoTree;
    final start = offsetM(t.lat, t.lon, 0, -400);
    store.moveUser(start);
    await tester.pumpWidget(
      AuthScope(
        auth: AuthStore(persist: false)..continueAsGuest(),
        child: RatschScope(
          store: store,
          child: MaterialApp(
            home: Scaffold(body: TreeProfileScreen(treeId: t.id)),
          ),
        ),
      ),
    );
    await tester.pump();

    FilledButton hang() =>
        tester.widget(find.widgetWithText(FilledButton, 'Hang something'));
    expect(hang().onPressed, isNull);
    expect(find.textContaining('to hang, take or read'), findsOneWidget);

    await tester.tap(find.textContaining('Walk there'));
    await tester.pump(const Duration(milliseconds: 300));
    // On the way: neither where you were nor there yet
    final halfway = store.distanceToM(t);
    expect(halfway, lessThan(400));
    expect(halfway, greaterThan(RatschStore.reachM));
    expect(store.walking, isTrue);
    expect(find.text('Walking…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    expect(store.walking, isFalse);
    expect(store.inReach(t), isTrue);
    expect(store.demoOverride, isTrue); // holds until "back to you"
    await tester.pump();
    expect(hang().onPressed, isNotNull);
    expect(find.textContaining('Walk there'), findsNothing);
  });
}
