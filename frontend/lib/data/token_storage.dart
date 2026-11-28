/// Where the auth token is kept between app starts: browser localStorage on
/// web, in memory elsewhere (swap in secure storage for native builds).
library;

export 'token_storage_memory.dart'
    if (dart.library.js_interop) 'token_storage_web.dart';
