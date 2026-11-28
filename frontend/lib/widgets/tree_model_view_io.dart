import 'dart:io';
import 'dart:typed_data';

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
    this.envelopes = 0,
    this.personal = 0,
    this.gifts = const [],
    this.mode,
  });

  final int backendId;

  /// The current weather, drawn into the model (rain, snow, sun, …); at
  /// night the tree is also shown darker.
  final Weather? weather;

  /// Envelopes pinned to the trunk: cream ones for unread notes on the
  /// tree, red ones ([personal]) for personal messages; 3 at most together.
  final int envelopes;
  final int personal;

  /// Gifts hanging from the crown, as item names (`brezn`, …), oldest first.
  final List<String> gifts;

  /// Season or festival look (`winter`, `christmas`, …); null = today's season.
  final String? mode;

  /// Shown when there is no viewer or loading fails (offline, not logged in, …).
  final Widget fallback;

  @override
  State<TreeModelView> createState() => _TreeModelViewState();
}

class _TreeModelViewState extends State<TreeModelView> {
  /// Model files per backend tree id, weather and envelopes. Each is kept on
  /// disk, so visited trees show up instantly, also after restarting the app;
  /// once per app start it is checked against the backend and updated if the
  /// model changed.
  static final Map<String, Future<File>> _cache = {};

  /// Bumped when a model on screen was replaced by a newer one, so the
  /// viewer shows it.
  static final _refreshed = ValueNotifier<int>(0);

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

  /// Darker at night, a little dimmer in the morning and evening.
  static double _exposure(DayTime? time) => switch (time) {
    DayTime.night => 0.6,
    DayTime.morning || DayTime.evening => 0.95,
    _ => 1.1,
  };

  @override
  void initState() {
    super.initState();
    if (_supported) {
      _file = _load(
        context,
        widget.backendId,
        widget.weather,
        widget.envelopes,
        widget.personal,
        widget.gifts,
        widget.mode,
      );
    }
  }

  static Future<File> _load(
    BuildContext context,
    int id,
    Weather? w,
    int envelopes,
    int personal,
    List<String> gifts,
    String? mode,
  ) {
    final api = AuthScope.read(context).api;
    // One model per tree, season, weather, envelopes and gifts (all drawn
    // into it).
    final key = [
      '$id',
      ?mode,
      ?w?.modelKey,
      if (envelopes > 0) 'mail$envelopes',
      if (personal > 0) 'red$personal',
      if (gifts.isNotEmpty) gifts.join('+'),
    ].join('-');
    // The app's cache folder on Android/iOS: kept across app starts.
    final file = File('${Directory.systemTemp.path}/tree_models/tree_$key.glb');
    Future<bool> download() => _download(
      file,
      (etag) => api.treeModelIfChanged(
        id,
        weather: w?.kind.name,
        intensity: w?.intensity,
        time: w?.time.name,
        envelopes: envelopes,
        personal: personal,
        gifts: gifts,
        mode: mode,
        etag: etag,
      ),
    );
    return _cache[key] ??= () async {
      if (await file.exists()) {
        // Show it right away, but ask the backend once per app start whether
        // the model changed (e.g. a fix to how trees look); swap it if so.
        download().then(
          (changed) => changed ? _refreshed.value++ : null,
          onError: (Object _) {}, // offline: keep the one we have
        );
        return file;
      }
      try {
        await download();
        return file;
      } catch (_) {
        _cache.remove(key); // retry next time
        rethrow;
      }
    }();
  }

  /// Fetches [file]'s model unless the backend says the kept one (by its
  /// ETag, stored next to it) is current. Returns whether the file changed.
  static Future<bool> _download(
    File file,
    Future<({Uint8List? bytes, String? etag})> Function(String? etag) fetch,
  ) async {
    final tagFile = File('${file.path}.etag');
    final known = await file.exists() && await tagFile.exists()
        ? await tagFile.readAsString()
        : null;
    final res = await fetch(known);
    if (res.bytes == null) return false; // unchanged
    await file.parent.create(recursive: true);
    // Write next to it first, so a cut-off download never looks complete.
    final part = File('${file.path}.part');
    await part.writeAsBytes(res.bytes!, flush: true);
    await part.rename(file.path);
    if (res.etag != null) {
      await tagFile.writeAsString(res.etag!);
    } else if (await tagFile.exists()) {
      await tagFile.delete();
    }
    return true;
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
          return Center(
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
        return ValueListenableBuilder<int>(
          valueListenable: _refreshed,
          builder: (context, version, _) => ModelViewer(
            key: ValueKey('${f.path}-$version'),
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
            // Plays the weather animation (falling rain, drifting clouds, …)
            autoPlay: true,
            shadowIntensity: 1,
            exposure: _exposure(widget.weather?.time),
            interactionPrompt: InteractionPrompt.none,
            backgroundColor: Colors.transparent,
            // The model is already downloaded; hide the loading bar at the top.
            relatedCss:
                'model-viewer::part(default-progress-bar) { display: none; }',
          ),
        );
      },
    );
  }
}
