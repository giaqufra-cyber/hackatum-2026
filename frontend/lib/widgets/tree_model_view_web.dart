import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../data/auth.dart';
import '../data/weather.dart';
import '../theme.dart';

/// Web: downloads the model with the auth token, hands it to a
/// `<model-viewer>` element as a blob URL, and lets you orbit around the tree.
///
/// When the weather, season, envelopes or gifts change, the model on screen
/// stays until the new one is downloaded and loaded into the same element
/// (the camera stays where it is); [onShown] tells when.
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

  /// Shown while loading fails (offline, not logged in, …).
  final Widget fallback;

  /// Called once the model for the current settings is on screen, or when it
  /// can't be shown (offline, …).
  final VoidCallback? onShown;

  @override
  State<TreeModelView> createState() => _TreeModelViewState();
}

class _TreeModelViewState extends State<TreeModelView> {
  /// Blob URLs per backend tree id and weather, so each is downloaded once
  /// per session.
  static final Map<String, Future<String>> _cache = {};

  /// The blob URL on screen (null until the first model is downloaded).
  String? _url;
  bool _failed = false;

  /// Bumped for each model asked for; only the newest one is shown.
  int _wanted = 0;
  web.HTMLElement? _viewer;

  @override
  void initState() {
    super.initState();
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
      _viewer?.setAttribute('exposure', _exposure(widget.weather?.time));
    }
  }

  /// Downloads (or takes from the cache) the model for the current settings
  /// and swaps it into the viewer; the one on screen stays meanwhile.
  void _fetch() {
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
    ).then((url) {
      if (!mounted || wanted != _wanted) return;
      if (url.isEmpty) {
        if (_url == null) setState(() => _failed = true);
        _shown(); // keep the one on screen
        return;
      }
      final viewer = _viewer;
      if (_url != null && viewer != null) {
        viewer
          ..setAttribute('exposure', _exposure(widget.weather?.time))
          ..setAttribute('src', url); // `load` fires when it's on screen
      }
      setState(() => _url = url);
    });
  }

  void _shown() {
    final onShown = widget.onShown;
    if (onShown == null) return;
    // Not while building: the parent may rebuild in it
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) onShown();
    });
  }

  /// Darker at night, a little dimmer in the morning and evening.
  static String _exposure(DayTime? time) => switch (time) {
    DayTime.night => '0.6',
    DayTime.morning || DayTime.evening => '0.95',
    _ => '1.1',
  };

  static Future<String> _load(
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
    return _cache[key] ??=
        api
            .treeModel(
              id,
              weather: w?.kind.name,
              intensity: w?.intensity,
              time: w?.time.name,
              envelopes: envelopes,
              personal: personal,
              treePosts: treePosts,
              gifts: gifts,
              mode: mode,
            )
            .then((bytes) {
              final blob = web.Blob(
                <JSAny>[bytes.toJS].toJS,
                web.BlobPropertyBag(type: 'model/gltf-binary'),
              );
              return web.URL.createObjectURL(blob);
            })
          ..catchError((Object _) {
            _cache.remove(key); // retry next time
            return '';
          });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.fallback;
    final url = _url;
    if (url == null) {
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
    // One element per tree; other models are swapped into it ([_fetch]).
    return HtmlElementView.fromTagName(
      key: ValueKey('viewer-${widget.backendId}'),
      tagName: 'model-viewer',
      onElementCreated: (Object e) {
        final el = e as web.HTMLElement;
        _viewer = el;
        el
          ..setAttribute('src', url)
          ..setAttribute('alt', '3D scan of the tree')
          ..setAttribute('camera-controls', '')
          // Same camera limits as on Android/iOS: free spin, limited
          // tilt, no panning.
          ..setAttribute('min-camera-orbit', 'auto 45deg auto')
          ..setAttribute('max-camera-orbit', 'auto 95deg auto')
          // Fixed field of view, so zooming can't narrow it further
          ..setAttribute('field-of-view', '30deg')
          ..setAttribute('min-field-of-view', '30deg')
          ..setAttribute('disable-pan', '')
          ..setAttribute('auto-rotate', '')
          // Plays the weather animation (falling rain, drifting clouds, …)
          ..setAttribute('autoplay', '')
          ..setAttribute('shadow-intensity', '1')
          ..setAttribute('exposure', _exposure(widget.weather?.time))
          ..setAttribute('interaction-prompt', 'none');
        var first = true;
        el.addEventListener(
          'load',
          ((web.Event _) {
            if (first) {
              // Let the camera get only 15% closer than where it starts
              // (percentages in min-camera-orbit don't limit the zoom).
              first = false;
              final orbit = (el as JSObject).callMethod<JSObject>(
                'getCameraOrbit'.toJS,
              );
              final r = (orbit['radius'] as JSNumber).toDartDouble;
              el.setAttribute('min-camera-orbit', 'auto 45deg ${r * 0.85}m');
            }
            _shown();
          }).toJS,
        );
        el.addEventListener('error', ((web.Event _) => _shown()).toJS);
        el.style
          ..width = '100%'
          ..height = '100%'
          ..backgroundColor = 'transparent';
      },
    );
  }
}
