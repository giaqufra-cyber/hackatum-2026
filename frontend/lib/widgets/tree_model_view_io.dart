import 'dart:io';

import 'package:flutter/material.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart'
    show AndroidWebViewPlatform;
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart'
    show WebViewPlatform;
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart'
    show WebKitWebViewPlatform;

import '../data/auth.dart';
import '../theme.dart';

/// Android/iOS: downloads the model with the auth token into a temp file and
/// shows it with `model_viewer_plus` (a WebView running `<model-viewer>`).
/// Desktop builds show [fallback].
class TreeModelView extends StatefulWidget {
  const TreeModelView({
    super.key,
    required this.backendId,
    required this.fallback,
  });

  final int backendId;

  /// Shown when there is no viewer or loading fails (offline, not logged in, …).
  final Widget fallback;

  @override
  State<TreeModelView> createState() => _TreeModelViewState();
}

class _TreeModelViewState extends State<TreeModelView> {
  /// Model files per backend tree id, so a model (~20 MB) is downloaded once
  /// per app run.
  static final Map<int, Future<File>> _cache = {};

  static bool get _supported {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    // Normally the generated plugin registrant sets this at startup; on some
    // runs it hasn't, so register the platform WebView here if needed.
    if (WebViewPlatform.instance == null) {
      if (Platform.isAndroid) {
        AndroidWebViewPlatform.registerWith();
      } else {
        WebKitWebViewPlatform.registerWith();
      }
    }
    return true;
  }

  Future<File>? _file;

  @override
  void initState() {
    super.initState();
    if (_supported) _file = _load(context, widget.backendId);
  }

  static Future<File> _load(BuildContext context, int id) {
    final api = AuthScope.read(context).api;
    return _cache[id] ??= () async {
      try {
        final bytes = await api.treeModel(id);
        final file = File('${Directory.systemTemp.path}/tree_model_$id.glb');
        return await file.writeAsBytes(bytes, flush: true);
      } catch (_) {
        _cache.remove(id); // retry next time
        rethrow;
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    if (file == null) return widget.fallback;
    return FutureBuilder<File>(
      future: file,
      builder: (context, snap) {
        if (snap.hasError) return widget.fallback;
        final f = snap.data;
        if (f == null) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: RatschColors.forest),
                SizedBox(height: 10),
                Text(
                  'Loading 3D scan…',
                  style: TextStyle(fontSize: 12, color: RatschColors.muted),
                ),
              ],
            ),
          );
        }
        return ModelViewer(
          key: ValueKey(f.path),
          src: Uri.file(f.path).toString(),
          alt: '3D scan of the tree',
          cameraControls: true,
          autoRotate: true,
          shadowIntensity: 1,
          exposure: 1.1,
          interactionPrompt: InteractionPrompt.none,
          backgroundColor: Colors.transparent,
        );
      },
    );
  }
}
