import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/auth.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/main.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Fake backend that knows one user, alice / password123.
MockClient _backend() => MockClient((req) async {
  final user = {'id': 7, 'username': 'alice', 'is_admin': true};
  if (req.url.path == '/auth/login') {
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    if (body['username'] == 'alice' && body['password'] == 'password123') {
      return http.Response(jsonEncode({'token': 't0k', 'user': user}), 200);
    }
    return http.Response(
      '<!doctype html><title>401</title><h1>Unauthorized</h1>'
      '<p>Invalid username or password</p>',
      401,
    );
  }
  if (req.url.path == '/auth/me' &&
      req.headers['Authorization'] == 'Bearer t0k') {
    return http.Response(jsonEncode(user), 200);
  }
  return http.Response('', 401);
});

Future<void> _pumpApp(WidgetTester tester, AuthStore auth) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RatschApp(
      store: RatschStore(simulateGps: false),
      auth: auth,
      playActivation: false,
    ),
  );
  await tester.pumpAndSettle();
}

AuthStore _signedOut() =>
    AuthStore(api: ApiClient(client: _backend()), persist: false)..restore();

void main() {
  testWidgets('Login: wrong password shows the server message', (tester) async {
    await _pumpApp(tester, _signedOut());
    expect(find.text('Welcome back'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'alice');
    await tester.enterText(find.byType(TextFormField).at(1), 'nope');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid username or password'), findsOneWidget);
  });

  testWidgets('Login: success opens the app and the profile card', (
    tester,
  ) async {
    final auth = _signedOut();
    await _pumpApp(tester, auth);

    await tester.enterText(find.byType(TextFormField).at(0), 'alice');
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(auth.isSignedIn, isTrue);
    expect(auth.api.token, 't0k');
    expect(find.text('Welcome back'), findsNothing);

    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    expect(find.text('alice'), findsOneWidget);
    expect(find.text('Member #7'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);

    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(auth.status, AuthStatus.signedOut);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('Register: short password is rejected before sending', (
    tester,
  ) async {
    await _pumpApp(tester, _signedOut());
    await tester.tap(find.text('New here? Create an account'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'bob');
    await tester.enterText(find.byType(TextFormField).at(1), 'short');
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();

    expect(find.text('Use at least 8 characters'), findsOneWidget);
  });

  testWidgets('Guest: can skip login and sees a guest profile', (
    tester,
  ) async {
    await _pumpApp(tester, _signedOut());
    await tester.tap(find.text('Continue without account'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    expect(find.text('Guest'), findsOneWidget);
    expect(find.text('Sign in or create account'), findsOneWidget);
  });
}
