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
  });

  final int backendId;

  /// The current weather, drawn into the model (rain, snow, sun, …); at
  /// night the tree is also shown darker.
  final Weather? weather;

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
    _url = _load(context, widget.backendId, widget.weather);
  }

  static Future<String> _load(BuildContext context, int id, Weather? w) {
    final api = AuthScope.read(context).api;
    // One model per tree and weather (the weather is drawn into it).
    final key = w == null ? '$id' : '$id-${w.modelKey}';
    return _cache[key] ??=
        api
            .treeModel(
              id,
              weather: w?.kind.name,
              intensity: w?.intensity,
              night: !(w?.isDay ?? true),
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
              ..setAttribute(
                'exposure',
                widget.weather?.isDay == false ? '0.6' : '1.1',
              )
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
