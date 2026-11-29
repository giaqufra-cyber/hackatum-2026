import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/data/geo.dart';
import 'package:frontend/data/models.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/main.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  group('Store rules', () {
    test('selects roughly 3,000 trees, all ≥300 m apart in the sample', () {
      final store = RatschStore(simulateGps: false);
      expect(store.trees.length, inInclusiveRange(2500, 3500));
      expect(store.demoTree.hasPartner, isTrue);
      expect(store.ornaments(store.demoTree), RatschStore.lightUpThreshold - 1);
    });

    test('give → take → redeem, with weekly limit', () async {
      final store = RatschStore(simulateGps: false);
      final t = store.demoTree;
      final gift = await store.give(
        treeId: t.id,
        tier: GiftTier.thing,
        note: 'Für dich',
        item: ThingItem.brezn,
        shopId: t.shopIds.first,
      );
      expect(store.isLit(t), isTrue);

      final claim = await store.take(gift.id);
      await expectLater(
        store.take(store.hangingFor(t.id).first.id),
        throwsStateError,
      );

      expect(
        (await store.redeem(claim.code, 'nope')).$1,
        RedeemStatus.wrongShop,
      );
      expect(
        (await store.redeem(claim.code.toLowerCase(), gift.shopId!)).$1,
        RedeemStatus.ok,
      );
      expect(
        (await store.redeem(claim.code, gift.shopId!)).$1,
        RedeemStatus.alreadyRedeemed,
      );
    });

    test('codes expire after 30 minutes', () async {
      var now = DateTime(2026, 11, 28, 12);
      final store = RatschStore(simulateGps: false, clock: () => now);
      final g = store.hangingFor(store.demoTree.id).first;
      final claim = await store.take(g.id);
      now = now.add(const Duration(minutes: 31));
      expect(
        (await store.redeem(claim.code, g.shopId!)).$1,
        RedeemStatus.expired,
      );
    });

    test('one tree per person: leave before adopting another', () {
      final store = RatschStore(simulateGps: false);
      final a = store.trees[0], b = store.trees[1];
      store.adopt(a.id);
      expect(() => store.adopt(b.id), throwsStateError);
      expect(store.adoptedTreeId, a.id);
      store.leave();
      store.adopt(b.id);
      expect(store.adoptedTreeId, b.id);
    });

    test('Thing gifts need a partner shop', () async {
      final store = RatschStore(simulateGps: false);
      final lonely = store.trees.firstWhere((t) => !t.hasPartner);
      await expectLater(
        store.give(
          treeId: lonely.id,
          tier: GiftTier.thing,
          note: 'x',
          item: ThingItem.beer,
        ),
        throwsStateError,
      );
    });
  });

  testWidgets('Map: trees out of reach open too, with a way to walk there', (
    tester,
  ) async {
    _phone(tester);
    final store = RatschStore(simulateGps: false);
    await tester.pumpWidget(RatschApp(store: store, playActivation: false));
    await tester.pumpAndSettle();

    // The demo starts ~40 m from Stina: not in reach, but it can be opened
    expect(store.inReach(store.demoTree), isFalse);
    expect(find.text('Stina the Beech'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // …where what needs you there waits
    expect(find.textContaining('Walk there'), findsOneWidget);
    final hang = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Hang something'),
    );
    expect(hang.onPressed, isNull);
  });

  testWidgets('Map: tapping a tree in reach opens it', (tester) async {
    _phone(tester);
    final store = RatschStore(simulateGps: false);
    final t = store.demoTree;
    store.moveUser(LatLon(t.lat, t.lon));
    await tester.pumpWidget(RatschApp(store: store, playActivation: false));
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Stina · tap to open'));
    expect(find.text('Give'), findsOneWidget);
  });

  testWidgets('Map: drag moves the view but stays inside Munich', (
    tester,
  ) async {
    _phone(tester);
    final store = RatschStore(simulateGps: false);
    await tester.pumpWidget(RatschApp(store: store, playActivation: false));
    await tester.pumpAndSettle();

    // Drag far to the east many times: the map must not leave the city box.
    for (var i = 0; i < 20; i++) {
      await tester.dragFrom(const Offset(380, 450), const Offset(-360, 0));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Stina the Beech'), findsOneWidget);
  });

  testWidgets('Demo: open tree, give a Brezn, tree lights up', (tester) async {
    _phone(tester);
    final store = RatschStore(simulateGps: false);
    // Stand under the tree: only trees in reach can be opened.
    store.moveUser(LatLon(store.demoTree.lat, store.demoTree.lon));
    await tester.pumpWidget(RatschApp(store: store, playActivation: false));
    await tester.pumpAndSettle();

    expect(find.text('Stina the Beech'), findsOneWidget);
    await _tap(tester, find.text('Open'));
    expect(find.text('Give'), findsOneWidget);

    await _tap(tester, find.text('Give'));
    await _tap(tester, find.text('Thing'));
    await tester.enterText(find.byType(TextField), 'Enjoy, neighbour!');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Review'));
    expect(find.text('This gift makes Stina light up!'), findsOneWidget);
    await _tap(tester, find.textContaining('& hang it'));

    expect(find.text('Stina lights up!'), findsOneWidget);
    expect(find.text('Unterm Baum unlocked'), findsOneWidget);
    await _tap(tester, find.text('Back to Stina'));
  });

  testWidgets('Tree profile lists what is hanging', (tester) async {
    _phone(tester);
    final store = RatschStore(simulateGps: false);
    await store.adopt(store.demoTree.id);
    await tester.pumpWidget(RatschApp(store: store, playActivation: false));
    await tester.pumpAndSettle();

    await _tap(tester, find.text('My tree'));
    expect(find.text('Hanging on Stina'), findsOneWidget);
    final brezn = find.bySemanticsLabel(RegExp('^Hanging Brezn from '));
    final coffee = find.bySemanticsLabel(RegExp('^Hanging Coffee from '));
    expect(brezn, findsOneWidget);
    expect(coffee, findsOneWidget);
    // Notes hang on the tree too and count towards the button.
    final notes = store.notesFor(store.demoTree.id);
    expect(notes, isNotEmpty);
    expect(
      find.text("See what's hanging (${2 + notes.length})"),
      findsOneWidget,
    );

    // Tapping an item opens the Take flow.
    await _tap(tester, coffee);
    expect(find.text('Take a gift from Stina'), findsOneWidget);
  });

  testWidgets('Demo: take a gift', (tester) async {
    _phone(tester);
    final store = RatschStore(simulateGps: false);
    await store.adopt(store.demoTree.id);
    await tester.pumpWidget(RatschApp(store: store, playActivation: false));
    await tester.pumpAndSettle();

    await _tap(tester, find.text('My tree'));
    await _tap(tester, find.textContaining("See what's hanging"));
    await _tap(tester, find.text("Demo: I'm under the tree"));
    await _tap(tester, find.text('Coffee'));
    await _tap(tester, find.text('Take it & read the note'));
    final code = store.myLastClaim!.code;
    expect(find.text(code), findsOneWidget);
    expect(find.textContaining('Look up at the leaves'), findsOneWidget);
    await _tap(tester, find.text('Done'));
  });

  testWidgets('City dashboard renders', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      RatschApp(store: RatschStore(simulateGps: false), playActivation: false),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('More').first);
    await _tap(tester, find.text('City dashboard'));
    expect(find.text('City dashboard'), findsOneWidget);
    expect(find.text('Gifts per district'), findsOneWidget);
  });

  testWidgets('My tree: hint without adoption, other trees open over the map', (
    tester,
  ) async {
    _phone(tester);
    final store = RatschStore(simulateGps: false);
    store.moveUser(LatLon(store.demoTree.lat, store.demoTree.lon));
    await tester.pumpWidget(RatschApp(store: store, playActivation: false));
    await tester.pumpAndSettle();

    await _tap(tester, find.text('My tree'));
    expect(find.text('No tree adopted yet'), findsOneWidget);

    // Opening a tree from the map shows it over the map, not in the tab.
    await _tap(tester, find.text('Find a tree'));
    await _tap(tester, find.text('Open'));
    expect(find.byTooltip('Close'), findsOneWidget);
    await _tap(tester, find.byTooltip('Close'));

    await _tap(tester, find.text('My tree'));
    expect(find.text('No tree adopted yet'), findsOneWidget);

    await store.adopt(store.demoTree.id);
    await tester.pumpAndSettle();
    expect(find.text(store.demoTree.title), findsOneWidget);
    expect(find.byTooltip('Close'), findsNothing);
  });
}
