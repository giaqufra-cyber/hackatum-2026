import 'package:web/web.dart' as web;

const _key = 'ratsch_auth_token';

Future<String?> readToken() async {
  try {
    return web.window.localStorage.getItem(_key);
  } catch (_) {
    return null; // storage blocked (e.g. private mode)
  }
}

Future<void> writeToken(String? token) async {
  try {
    if (token == null) {
      web.window.localStorage.removeItem(_key);
    } else {
      web.window.localStorage.setItem(_key, token);
    }
  } catch (_) {
    // Not persisted; the session still works until the tab closes.
  }
}
