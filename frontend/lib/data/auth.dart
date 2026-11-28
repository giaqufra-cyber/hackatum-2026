import 'package:flutter/widgets.dart';

import 'api.dart';
import 'token_storage.dart' as storage;

enum AuthStatus {
  /// Checking a saved token on start.
  restoring,

  /// Needs to log in or register.
  signedOut,

  /// Uses the app without an account (demo mode, nothing is sent to the server).
  guest,

  /// Logged in with a valid token.
  signedIn,
}

/// Login state. Keeps the token in [storage] so the user stays logged in
/// across restarts (backend tokens are valid for 365 days).
class AuthStore extends ChangeNotifier {
  AuthStore({ApiClient? api, this.persist = true}) : api = api ?? ApiClient();

  /// Starts directly in guest mode without touching the network or storage.
  /// Used by widget tests and demos.
  AuthStore.guest() : api = ApiClient(), persist = false {
    _status = AuthStatus.guest;
  }

  final ApiClient api;
  final bool persist;

  AuthStatus _status = AuthStatus.restoring;
  AuthStatus get status => _status;

  ApiUser? _user;
  ApiUser? get user => _user;

  bool get isSignedIn => _status == AuthStatus.signedIn;

  /// Shown on the login screen when a saved session could not be restored.
  String? restoreError;

  /// Loads a saved token and checks it with `GET /auth/me`.
  Future<void> restore() async {
    if (_status != AuthStatus.restoring) return;
    final token = persist ? await _readToken() : null;
    if (token == null) {
      _set(AuthStatus.signedOut);
      return;
    }
    api.token = token;
    try {
      _user = await api.me();
      _set(AuthStatus.signedIn);
    } on ApiException catch (e) {
      api.token = null;
      if (e.statusCode == 401) {
        await _writeToken(null); // expired or revoked
        restoreError = 'Your session expired. Please sign in again.';
      } else {
        restoreError = e.message; // offline: keep the token for next time
      }
      _set(AuthStatus.signedOut);
    }
  }

  /// Throws [ApiException] with a user-facing message on failure.
  Future<void> login(String username, String password) =>
      _signIn(api.login(username.trim(), password));

  /// Throws [ApiException] with a user-facing message on failure.
  Future<void> register(String username, String password) =>
      _signIn(api.register(username.trim(), password));

  Future<void> _signIn(Future<(String, ApiUser)> request) async {
    final (token, user) = await request;
    api.token = token;
    _user = user;
    restoreError = null;
    await _writeToken(token);
    _set(AuthStatus.signedIn);
  }

  void continueAsGuest() {
    _user = null;
    _set(AuthStatus.guest);
  }

  /// The backend has no logout endpoint: the client just drops the token.
  Future<void> signOut() async {
    api.token = null;
    _user = null;
    restoreError = null;
    await _writeToken(null);
    _set(AuthStatus.signedOut);
  }

  void _set(AuthStatus status) {
    _status = status;
    notifyListeners();
  }

  Future<String?> _readToken() async => storage.readToken();

  Future<void> _writeToken(String? token) async {
    if (persist) await storage.writeToken(token);
  }
}

class AuthScope extends InheritedNotifier<AuthStore> {
  const AuthScope({super.key, required AuthStore auth, required super.child})
    : super(notifier: auth);

  static AuthStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuthScope>()!.notifier!;

  /// Read without subscribing to changes (for callbacks).
  static AuthStore read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AuthScope>()!.notifier!;
}
