import 'package:shared_preferences/shared_preferences.dart';

const _key = 'ratsch_auth_token';

Future<String?> readToken() async {
  try {
    return (await SharedPreferences.getInstance()).getString(_key);
  } catch (_) {
    return null; // storage unavailable: start signed out
  }
}

Future<void> writeToken(String? token) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (token == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, token);
    }
  } catch (_) {
    // Not persisted; the session still works until the app closes.
  }
}
