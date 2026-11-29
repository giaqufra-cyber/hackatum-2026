import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:webview_flutter/webview_flutter.dart' show WebViewController;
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
///
/// When the weather, season, envelopes or gifts change, the model on screen
/// stays until the new one is downloaded and loaded, then is swapped in the
/// same viewer (the camera stays where it is); [onShown] tells when.
class TreeModelView extends StatefulWidget {
  const TreeModelView({
    super.key,
    required this.backendId,
    required this.fallback,
    this.weather,
    this.envelopes = 0,
    this.personal = 0,
    this.treePosts = 0,
    this.gifts = const [],
    this.mode,
    this.onShown,
  });

  final int backendId;

  /// The current weather, drawn into the model (rain, snow, sun, …); at
  /// night the tree is also shown darker.
  final Weather? weather;

  /// Envelopes pinned to the trunk: cream ones for unread notes on the
  /// tree, red ones ([personal]) for personal messages; 3 at most together.
  final int envelopes;
  final int personal;

  /// Green ones for the tree's own posts (activity suggestions).
  final int treePosts;

  /// Gifts hanging from the crown, as item names (`brezn`, …), oldest first.
  final List<String> gifts;

  /// Season or festival look (`winter`, `christmas`, …); null = today's season.
  final String? mode;

  /// Shown when there is no viewer or loading fails (offline, not logged in, …).
  final Widget fallback;

  /// Called once the model for the current settings is on screen, or when it
  /// can't be shown (no viewer, offline, …).
  final VoidCallback? onShown;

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
  /// Also reports every finished model load to Flutter ([_channel]).
  static const _zoomLimitJs = '''
customElements.whenDefined('model-viewer').then(function () {
  document.querySelectorAll('model-viewer').forEach(function (mv) {
    function limit() {
      var r = mv.getCameraOrbit().radius;
      mv.minCameraOrbit = 'auto 45deg ' + (r * 0.85) + 'm';
    }
    if (mv.loaded) limit(); else mv.addEventListener('load', limit, {once: true});
    function loaded() { TreeModel.postMessage(mv.src); }
    if (mv.loaded) loaded();
    mv.addEventListener('load', loaded);
    mv.addEventListener('error', loaded);
  });
});
''';
  static const _channel = 'TreeModel';

  /// The model file on screen (null until the first one is downloaded).
  File? _file;

  /// Bumped for each model asked for; only the newest one is shown.
  int _wanted = 0;
  bool _failed = false;
  WebViewController? _viewer;

  /// How often the viewer has been told to load another file.
  int _swaps = 0;

  /// Darker at night, a little dimmer in the morning and evening.
  static double _exposure(DayTime? time) => switch (time) {
    DayTime.night => 0.6,
    DayTime.morning || DayTime.evening => 0.95,
    _ => 1.1,
  };

  @override
  void initState() {
    super.initState();
    _refreshed.addListener(_reload);
    _fetch();
  }

  @override
  void didUpdateWidget(TreeModelView old) {
    super.didUpdateWidget(old);
    if (old.backendId != widget.backendId ||
        old.weather?.modelKey != widget.weather?.modelKey ||
        old.envelopes != widget.envelopes ||
        old.personal != widget.personal ||
        old.treePosts != widget.treePosts ||
        old.mode != widget.mode ||
        old.gifts.join('+') != widget.gifts.join('+')) {
      _fetch();
    } else if (old.weather?.time != widget.weather?.time) {
      _exposureNow();
    }
  }

  @override
  void dispose() {
    _refreshed.removeListener(_reload);
    super.dispose();
  }

  /// Downloads (or takes from the cache) the model for the current settings
  /// and swaps it in; the one on screen stays meanwhile.
  void _fetch() {
    if (!_supported) {
      _shown();
      return;
    }
    final wanted = ++_wanted;
    _load(
      context,
      widget.backendId,
      widget.weather,
      widget.envelopes,
      widget.personal,
      widget.treePosts,
      widget.gifts,
      widget.mode,
    ).then(
      (file) {
        if (!mounted || wanted != _wanted) return;
        final first = _file == null;
        setState(() {
          _file = file;
          _failed = false;
        });
        // The viewer's server reads the new path from the rebuilt widget
        if (!first) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _swap());
        }
      },
      onError: (Object _) {
        if (!mounted || wanted != _wanted) return;
        if (_file == null) setState(() => _failed = true);
        _shown(); // keep the one on screen
      },
    );
  }

  /// The backend had a newer version of a model: show it.
  void _reload() {
    if (_file != null) _swap();
  }

  /// Tells the viewer to load the file again from its server (which now
  /// serves [_file]); `<model-viewer>` keeps the old model until it's ready.
  void _swap() {
    final viewer = _viewer;
    if (!mounted || viewer == null) return;
    _swaps++;
    unawaited(
      viewer
          .runJavaScript(
            "var mv = document.querySelector('model-viewer');"
            'mv.exposure = ${_exposure(widget.weather?.time)};'
            "mv.src = '/model?v=$_swaps';",
          )
          .catchError((Object _) => _shown()),
    );
  }

  void _exposureNow() => unawaited(
    _viewer
        ?.runJavaScript(
          "document.querySelector('model-viewer').exposure = "
          '${_exposure(widget.weather?.time)};',
        )
        .catchError((Object _) {}),
  );

  void _shown() {
    final onShown = widget.onShown;
    if (onShown == null) return;
    // Not while building: the parent may rebuild in it
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) onShown();
    });
  }

  static Future<File> _load(
    BuildContext context,
    int id,
    Weather? w,
    int envelopes,
    int personal,
    int treePosts,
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
      if (treePosts > 0) 'green$treePosts',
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
        treePosts: treePosts,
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
    final f = _file;
    if (!_supported || _failed) return widget.fallback;
    if (f == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: RatschColors.forest),
            SizedBox(height: 10),
            Text(
              'Loading 3D scan…',
              style: TextStyle(fontSize: 14, color: RatschColors.muted),
            ),
          ],
        ),
      );
    }
    // One viewer per tree; other models are swapped into it ([_swap]).
    return ModelViewer(
      key: ValueKey('viewer-${widget.backendId}'),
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
      relatedCss: 'model-viewer::part(default-progress-bar) { display: none; }',
      onWebViewCreated: (controller) => _viewer = controller,
      javascriptChannels: {
        JavascriptChannel(_channel, onMessageReceived: (_) => _shown()),
      },
    );
  }
}
