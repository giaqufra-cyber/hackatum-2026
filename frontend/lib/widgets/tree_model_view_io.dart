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
import '../data/weather.dart';
import '../theme.dart';

/// Android/iOS: downloads the model with the auth token into a temp file and
/// shows it with `model_viewer_plus` (a WebView running `<model-viewer>`).
/// Desktop builds show [fallback].
class TreeModelView extends StatefulWidget {
  const TreeModelView({
    super.key,
    required this.backendId,
    required this.fallback,
    this.weather,
  });

  final int backendId;

  /// Adds the animated low-poly sky for this weather to the model.
  final Weather? weather;

  /// Shown when there is no viewer or loading fails (offline, not logged in, …).
  final Widget fallback;

  @override
  State<TreeModelView> createState() => _TreeModelViewState();
}

class _TreeModelViewState extends State<TreeModelView> {
  /// Model files per backend tree id and weather, so each is downloaded once
  /// per app run.
  static final Map<String, Future<File>> _cache = {};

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

  /// Once the model is loaded, lets the camera get only 15% closer than
  /// where it starts. Percentages in `min-camera-orbit` don't limit the zoom,
  /// so this reads the start distance in metres and sets it from that.
  static const _zoomLimitJs = '''
customElements.whenDefined('model-viewer').then(function () {
  document.querySelectorAll('model-viewer').forEach(function (mv) {
    function limit() {
      var r = mv.getCameraOrbit().radius;
      mv.minCameraOrbit = 'auto 45deg ' + (r * 0.85) + 'm';
    }
    if (mv.loaded) limit(); else mv.addEventListener('load', limit);
  });
});
''';

  Future<File>? _file;

  @override
  void initState() {
    super.initState();
    if (_supported) _file = _load(context, widget.backendId, widget.weather);
  }

  static Future<File> _load(BuildContext context, int id, Weather? w) {
    final api = AuthScope.read(context).api;
    final key = w == null
        ? '$id'
        : '$id-${w.apiName}-${w.isDay ? 'day' : 'night'}-${w.intensity}';
    return _cache[key] ??= () async {
      try {
        final bytes = await api.treeModel(
          id,
          weather: w?.apiName,
          intensity: w?.intensity,
          night: !(w?.isDay ?? true),
        );
        final file = File('${Directory.systemTemp.path}/tree_model_$key.glb');
        return await file.writeAsBytes(bytes, flush: true);
      } catch (_) {
        _cache.remove(key); // retry next time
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
          // Spin freely around the trunk, but tilt only between a slightly
          // raised view and just below eye level (never straight above or
          // below), and no panning.
          // Zoom: a fixed field of view, or model-viewer keeps zooming by
          // narrowing it; how close the camera may get is set in [_zoomLimitJs].
          minCameraOrbit: 'auto 45deg auto',
          fieldOfView: '30deg',
          minFieldOfView: '30deg',
          relatedJs: _zoomLimitJs,
          maxCameraOrbit: 'auto 95deg auto',
          disablePan: true,
          autoRotate: true,
          // Plays the weather animation (rain, snow, drifting clouds, …)
          autoPlay: true,
          shadowIntensity: 1,
          exposure: widget.weather?.isDay == false ? 0.6 : 1.1,
          interactionPrompt: InteractionPrompt.none,
          backgroundColor: Colors.transparent,
          // The model is already downloaded; hide the loading bar at the top.
          relatedCss:
              'model-viewer::part(default-progress-bar) { display: none; }',
        );
      },
    );
  }
}
