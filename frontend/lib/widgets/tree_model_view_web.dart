import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../data/auth.dart';
import '../theme.dart';

/// Web: downloads the model with the auth token, hands it to a
/// `<model-viewer>` element as a blob URL, and lets you orbit around the tree.
class TreeModelView extends StatefulWidget {
  const TreeModelView({
    super.key,
    required this.backendId,
    required this.fallback,
  });

  final int backendId;

  /// Shown while loading fails (offline, not logged in, …).
  final Widget fallback;

  @override
  State<TreeModelView> createState() => _TreeModelViewState();
}

class _TreeModelViewState extends State<TreeModelView> {
  /// Blob URLs per backend tree id, so a model (~20 MB) is downloaded once
  /// per session.
  static final Map<int, Future<String>> _cache = {};

  late Future<String> _url;

  @override
  void initState() {
    super.initState();
    _url = _load(context, widget.backendId);
  }

  static Future<String> _load(BuildContext context, int id) {
    final api = AuthScope.read(context).api;
    return _cache[id] ??= api.treeModel(id).then((bytes) {
      final blob = web.Blob(
        <JSAny>[bytes.toJS].toJS,
        web.BlobPropertyBag(type: 'model/gltf-binary'),
      );
      return web.URL.createObjectURL(blob);
    })..catchError((Object _) {
      _cache.remove(id); // retry next time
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
              ..setAttribute('auto-rotate', '')
              ..setAttribute('shadow-intensity', '1')
              ..setAttribute('exposure', '1.1')
              ..setAttribute('interaction-prompt', 'none');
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
