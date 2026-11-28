/// 3D view of a scanned tree (`GET /trees/<id>/model`).
///
/// On web it uses Google's `<model-viewer>` element (loaded in
/// web/index.html); Android/iOS use the
/// `model_viewer_plus` WebView; other platforms show [TreeModelView.fallback].
library;

export 'tree_model_view_io.dart'
    if (dart.library.js_interop) 'tree_model_view_web.dart';
