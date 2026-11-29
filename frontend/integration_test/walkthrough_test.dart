// A scripted tour of the app for a demo video: Anna (demo data, see
// backend/seed_demo.py) signs in, looks around the 3D map, opens her tree by
// Marienplatz, walks there, chats with it, reads the tree's suggestion and a
// personal letter, and hangs a note.
//
// Run it on a simulator while recording the screen, e.g.
//   xcrun simctl io booted recordVideo walkthrough.mov &
//   flutter test integration_test/walkthrough_test.dart -d <simulator>
//       --dart-define=API_URL=http://localhost:5001
// The pauses are for the viewer; everything runs in real time.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/main.dart' as app;
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Draw every frame as on a phone, so animations play while we wait
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('walkthrough', (tester) async {
    Future<void> wait(double seconds) async {
      final end = DateTime.now().add(
        Duration(milliseconds: (seconds * 1000).round()),
      );
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    /// Waits up to [seconds] for [finder] to show up.
    Future<bool> waitFor(Finder finder, {double seconds = 20}) async {
      final end = DateTime.now().add(Duration(seconds: seconds.round()));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 100));
        if (finder.evaluate().isNotEmpty) return true;
      }
      return false;
    }

    Future<void> tap(Finder finder, {double after = 1.2}) async {
      if (!await waitFor(finder, seconds: 8)) {
        debugPrint('WALKTHROUGH: not found: $finder');
        return;
      }
      await tester.tap(finder.first, warnIfMissed: false);
      await wait(after);
    }

    /// Types like a person, letter by letter.
    Future<void> type(Finder field, String text) async {
      await tester.tap(field, warnIfMissed: false);
      await wait(0.3);
      for (var i = 1; i <= text.length; i++) {
        await tester.enterText(field, text.substring(0, i));
        await tester.pump(const Duration(milliseconds: 70));
      }
      await wait(0.5);
    }

    app.main();
    debugPrint('WALKTHROUGH START ${DateTime.now().toIso8601String()}');

    // --- Sign in ---------------------------------------------------------------
    await waitFor(find.byType(TextFormField), seconds: 30);
    await wait(1.5);
    await type(find.byType(TextFormField).at(0), 'Anna');
    await type(find.byType(TextFormField).at(1), 'baum1234');
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(0.6);
    await tap(find.widgetWithText(FilledButton, 'Sign in'), after: 4);

    // --- The 3D map --------------------------------------------------------------
    await wait(3);
    final map = find.byType(app.HomeShell);
    final centre = tester.getCenter(map);
    await tester.timedDragFrom(
      centre,
      const Offset(-140, 90),
      const Duration(milliseconds: 1400),
    );
    await wait(2);
    await tap(find.byTooltip('Zoom out'), after: 1.5);
    await tap(find.byTooltip('Zoom out'), after: 2.5);
    await tap(find.byTooltip('Zoom out'), after: 2.5);
    await tap(find.byTooltip('Zoom in'), after: 1.2);
    await tap(find.byTooltip('Zoom in'), after: 1.2);
    await tap(find.byTooltip('Zoom in'), after: 2);
    await tap(find.byTooltip('Flat map'), after: 2.5);
    await tap(find.byTooltip('3D map'), after: 2.5);

    // --- Anna's tree by Marienplatz -------------------------------------------------
    await tap(find.text('My tree'), after: 8); // the 3D model loads
    await tap(find.text('Autumn'), after: 5); // season preview
    await tap(find.text('Winter'), after: 5);
    await tap(find.text('Christmas'), after: 6);
    await tap(find.textContaining('Walk there'), after: 4);

    // --- A word with the tree ----------------------------------------------------------
    final chat = find.byType(TextField);
    if (await waitFor(chat, seconds: 5)) {
      await type(chat.last, 'Hi! Are you ready for the Christkindlmarkt?');
      await tap(find.byTooltip('Send'), after: 9);
    }

    // --- Messages: the tree's idea and a personal letter ----------------------------
    await tap(find.byIcon(Icons.forum_outlined), after: 3);
    await tap(find.textContaining('has an idea for you all'), after: 5);
    await tap(find.text('Close'), after: 2);
    await tap(find.textContaining('left you a message'), after: 5);
    await tap(find.text('Close'), after: 2.5);
    await tap(find.byTooltip('Back to tree'), after: 2);

    // --- Hang a note ---------------------------------------------------------------
    await tester.scrollUntilVisible(
      find.text('Hang something'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(find.text('Hang something'), after: 2);
    await tap(find.text('Words'), after: 1.5);
    await type(
      find.byType(TextField).first,
      'Servus neighbours! Glühwein at the tree on Saturday?',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(1);
    await tap(find.text('Review'), after: 2.5);
    await tap(find.text('Confirm gift'), after: 5);
    await tap(find.textContaining('Back to'), after: 6);

    debugPrint('WALKTHROUGH END ${DateTime.now().toIso8601String()}');
  });
}
