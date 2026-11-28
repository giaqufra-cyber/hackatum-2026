import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/geo.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/main.dart';

void main() {
  testWidgets('your home tree has a heart on its pin, even out of reach', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final store = RatschStore(simulateGps: false);
    final home = store.demoTree;
    await store.adopt(home.id);
    // A bit away from it, out of reach
    store.moveUser(offsetM(home.lat, home.lon, 60, 0));
    await tester.pumpWidget(RatschApp(store: store, playActivation: false));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.text(home.name), findsNothing); // just the heart, no tag

    // Next to it, it can be opened like any tree in reach
    store.moveUser(LatLon(home.lat, home.lon));
    await tester.pump();
    expect(find.text('${home.name} · tap to open'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);

    // Without a home tree, no marker
    await store.leave();
    await tester.pump();
    expect(find.byIcon(Icons.favorite), findsNothing);
  });
}
