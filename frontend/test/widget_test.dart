import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/main.dart';
import 'package:frontend/screens/connect_unlock_screen.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Connect unlock: root & connect when inside radius', (tester) async {
    _phone(tester);
    var opened = false;
    await tester.pumpWidget(_host(ConnectUnlockScreen(
      simulateWalk: false,
      startDistanceMeters: 18,
      onUnlocked: () => opened = true,
    )));
    await tester.pumpAndSettle();

    expect(find.text("You're here!"), findsOneWidget);
    await _tapText(tester, 'Root & connect');
    expect(find.text("You're rooted!"), findsOneWidget);
    await _tapText(tester, "Open Stina's wall");
    expect(opened, isTrue);
  });

  testWidgets('Connect unlock: locked while far away', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_host(const ConnectUnlockScreen(simulateWalk: false)));
    await tester.pumpAndSettle();
    expect(find.text('Almost there!'), findsOneWidget);
    expect(find.text('Unlock when closer'), findsOneWidget);
  });

  testWidgets('Explore filters by species', (tester) async {
    _phone(tester);
    await tester.pumpWidget(const WurzelApp(simulateWalk: false));
    await tester.pumpAndSettle();
    expect(find.text('Trees near you'), findsOneWidget);
    expect(find.text('Stina the Beech'), findsOneWidget);

    await tester.tap(find.text('Oak'));
    await tester.pumpAndSettle();
    expect(find.text('Ottilie the Oak'), findsOneWidget);
    expect(find.text('Stina the Beech'), findsNothing);
  });

  testWidgets('Full flow: explore → tree → connect → wall post', (tester) async {
    _phone(tester);
    await tester.pumpWidget(const WurzelApp());
    await tester.pumpAndSettle();

    // Explore → Tree profile.
    await tester.tap(find.text('Stina the Beech'));
    await tester.pumpAndSettle();
    expect(find.text('Rooted here'), findsOneWidget);

    // Locked → go connect, walk until inside the radius.
    await _tapText(tester, 'Walk to Stina to unlock');
    expect(find.text('Almost there!'), findsOneWidget);
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    await _tapText(tester, 'Root & connect');
    await _tapText(tester, "Open Stina's wall");

    // Wall: post a message.
    expect(find.text('MESSAGE WALL'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Hallo Stina!');
    await tester.tap(find.byTooltip('Post'));
    await tester.pumpAndSettle();
    expect(find.text('Hallo Stina!'), findsOneWidget);

    // Tree tab now shows it as the latest post and is unlocked.
    await tester.tap(find.text('Tree'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Hallo Stina!'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Hallo Stina!'), findsOneWidget);
    expect(find.text('Leave a message for Stina'), findsOneWidget);
  });
}
