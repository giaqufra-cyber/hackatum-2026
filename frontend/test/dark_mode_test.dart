import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/main.dart';
import 'package:frontend/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the ⋮ menu switches between the light and dark look', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await tester.pumpWidget(
      RatschApp(store: RatschStore(), theme: theme, playActivation: false),
    );
    await tester.pump();
    Color background() =>
        tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor ??
        Theme.of(tester.element(find.byType(Scaffold).first))
            .scaffoldBackgroundColor;
    final light = background();
    expect(RatschColors.dark, isFalse);

    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark mode'));
    await tester.pumpAndSettle();
    expect(RatschColors.dark, isTrue);
    expect(background(), isNot(light));
    expect(
      (await SharedPreferences.getInstance()).getBool('ratsch_dark_mode'),
      isTrue,
    );

    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    expect(find.text('Light mode'), findsOneWidget);
    await tester.tap(find.text('Light mode'));
    await tester.pumpAndSettle();
    expect(RatschColors.dark, isFalse);
    expect(background(), light);
  });

  test('a saved choice wins over the phone setting', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({'ratsch_dark_mode': true});
    final theme = ThemeController();
    await theme.restore();
    expect(theme.dark, isTrue);
  });
}
