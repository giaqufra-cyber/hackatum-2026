import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/screens/report_problem_screen.dart';
import 'package:frontend/theme.dart';

void main() {
  testWidgets('reporting a problem at a tree shows a reference and the next '
      'steps', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = RatschStore(simulateGps: false);
    final tree = store.trees.first;
    await tester.pumpWidget(
      RatschScope(
        store: store,
        child: MaterialApp(
          theme: buildRatschTheme(),
          home: ReportProblemScreen(treeId: tree.id),
        ),
      ),
    );
    expect(find.text(tree.title), findsOneWidget);

    // Can't send before choosing what's wrong
    final send = find.widgetWithText(FilledButton, 'Send report');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    await tester.tap(find.text('Broken or hanging branch'));
    await tester.ensureVisible(find.text('It could hurt someone'));
    await tester.tap(find.text('It could hurt someone'));
    await tester.pump();
    expect(find.textContaining('call 112'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField),
      'A big branch hangs over the path.',
    );
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(find.text('1 / 3'), findsOneWidget);

    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pump();
    expect(find.text('Sending…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Report sent'), findsOneWidget);
    expect(find.textContaining('MUC-GB-'), findsOneWidget);
    expect(find.text('Urgent'), findsOneWidget);
    expect(find.text('1 attached'), findsOneWidget);
    expect(find.text('Received'), findsOneWidget);
  });
}
