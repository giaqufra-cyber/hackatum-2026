import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../data/auth.dart';
import '../data/weather.dart';
import '../theme.dart';

/// Web: downloads the model with the auth token, hands it to a
/// `<model-viewer>` element as a blob URL, and lets you orbit around the tree.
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

  /// Shown while loading fails (offline, not logged in, …).
  final Widget fallback;

  @override
  State<TreeModelView> createState() => _TreeModelViewState();
}

class _TreeModelViewState extends State<TreeModelView> {
  /// Blob URLs per backend tree id and weather, so each is downloaded once
  /// per session.
  static final Map<String, Future<String>> _cache = {};

  late Future<String> _url;

  @override
  void initState() {
    super.initState();
    _url = _load(
      context,
      widget.backendId,
      widget.weather,
      widget.envelopes,
      widget.personal,
      widget.gifts,
      widget.mode,
    );
  }

  static Future<String> _load(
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
    return _cache[key] ??=
        api
            .treeModel(
              id,
              weather: w?.kind.name,
              intensity: w?.intensity,
              time: w?.time.name,
              envelopes: envelopes,
              personal: personal,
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
    return FutureBuilder<String>(
      future: _url,
      builder: (context, snap) {
        if (snap.hasError) return widget.fallback;
        final url = snap.data;
        if (url == null) {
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
        return HtmlElementView.fromTagName(
          key: ValueKey(url),
          tagName: 'model-viewer',
          onElementCreated: (Object e) {
            final el = e as web.HTMLElement;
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
              ..setAttribute('exposure', switch (widget.weather?.time) {
                DayTime.night => '0.6',
                DayTime.morning || DayTime.evening => '0.95',
                _ => '1.1',
              })
              ..setAttribute('interaction-prompt', 'none');
            // Once loaded, let the camera get only 15% closer than where it
            // starts (percentages in min-camera-orbit don't limit the zoom).
            el.addEventListener(
              'load',
              ((web.Event _) {
                final orbit = (el as JSObject).callMethod<JSObject>(
                  'getCameraOrbit'.toJS,
                );
                final r = (orbit['radius'] as JSNumber).toDartDouble;
                el.setAttribute('min-camera-orbit', 'auto 45deg ${r * 0.85}m');
              }).toJS,
            );
            el.style
              ..width = '100%'
              ..height = '100%'
              ..backgroundColor = 'transparent';
          },
        );
      },
    );
  }
}
