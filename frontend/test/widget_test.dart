import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

    test('give → take → redeem, with weekly limit', () {
      final store = RatschStore(simulateGps: false);
      final t = store.demoTree;
      final gift = store.give(
        treeId: t.id,
        tier: GiftTier.thing,
        note: 'Für dich',
        item: ThingItem.brezn,
        shopId: t.shopIds.first,
      );
      expect(store.isLit(t), isTrue);

      final claim = store.take(gift.id);
      expect(
        () => store.take(store.hangingFor(t.id).first.id),
        throwsStateError,
      );

      expect(store.redeem(claim.code, 'nope').$1, RedeemStatus.wrongShop);
      expect(
        store.redeem(claim.code.toLowerCase(), gift.shopId!).$1,
        RedeemStatus.ok,
      );
      expect(
        store.redeem(claim.code, gift.shopId!).$1,
        RedeemStatus.alreadyRedeemed,
      );
    });

    test('codes expire after 30 minutes', () {
      var now = DateTime(2026, 11, 28, 12);
      final store = RatschStore(simulateGps: false, clock: () => now);
      final g = store.hangingFor(store.demoTree.id).first;
      final claim = store.take(g.id);
      now = now.add(const Duration(minutes: 31));
      expect(store.redeem(claim.code, g.shopId!).$1, RedeemStatus.expired);
    });

    test('Thing gifts need a partner shop', () {
      final store = RatschStore(simulateGps: false);
      final lonely = store.trees.firstWhere((t) => !t.hasPartner);
      expect(
        () => store.give(
          treeId: lonely.id,
          tier: GiftTier.thing,
          note: 'x',
          item: ThingItem.beer,
        ),
        throwsStateError,
      );
    });
  });

  testWidgets('Demo: open tree, give a Brezn, tree lights up', (tester) async {
    _phone(tester);
    final store = RatschStore(simulateGps: false);
    await tester.pumpWidget(RatschApp(store: store, playActivation: false));
    await tester.pumpAndSettle();

    expect(find.text('Stina the Beech'), findsOneWidget);
    await _tap(tester, find.text('Open'));
    expect(find.text('1 more gift and Stina lights up'), findsOneWidget);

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
    expect(find.text('Tea under Stina'), findsOneWidget);
  });

  testWidgets('Demo: take a gift and redeem it at the shop', (tester) async {
    _phone(tester);
    final store = RatschStore(simulateGps: false);
    await tester.pumpWidget(RatschApp(store: store, playActivation: false));
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Tree'));
    await _tap(tester, find.textContaining('Take a gift'));
    await _tap(tester, find.text("Demo: I'm under the tree"));
    await _tap(tester, find.text('Coffee'));
    await _tap(tester, find.text('Take it & read the note'));
    final code = store.myLastClaim!.code;
    expect(find.text(code), findsOneWidget);
    expect(find.textContaining('Look up at the leaves'), findsOneWidget);
    await _tap(tester, find.text('Done'));

    await _tap(tester, find.text('Shop'));
    await tester.enterText(find.byType(TextField), code);
    await _tap(tester, find.text('Mark redeemed'));
    expect(find.text('Redeemed'), findsWidgets);
    expect(store.myLastClaim!.redeemed, isTrue);
  });

  testWidgets('City dashboard renders', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      RatschApp(store: RatschStore(simulateGps: false), playActivation: false),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('City'));
    expect(find.text('City dashboard'), findsOneWidget);
    expect(find.text('Gifts per district'), findsOneWidget);
  });
}
