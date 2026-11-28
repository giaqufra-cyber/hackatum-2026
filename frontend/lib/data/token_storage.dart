/// Where the auth token is kept between app starts: browser localStorage on
/// web, shared_preferences (SharedPreferences / NSUserDefaults / file)
/// on native builds.
library;

export 'token_storage_native.dart'
    if (dart.library.js_interop) 'token_storage_web.dart';
