import 'package:flutter/widgets.dart';

import 'api.dart';

/// A real, measured tree from the backend dataset (`GET /trees`).
///
/// Not to be confused with [RatschTree] (the mock community trees): these are
/// the ~3,700 scanned street trees, shown as a background layer on the map.
class DataTree {
  const DataTree({
    required this.id,
    required this.lat,
    required this.lon,
    this.type,
    this.heightM,
    this.dbhM,
    this.crownDiameterM,
    this.hasModel = false,
    this.adopterCount = 0,
    this.activity = 0,
    this.introduction,
  });

  /// Null when the tree has no coordinates (it can't be shown on a map).
  static DataTree? fromJson(Map<String, dynamic> json) {
    final lat = (json['latitude'] as num?)?.toDouble();
    final lon = (json['longitude'] as num?)?.toDouble();
    if (lat == null || lon == null) return null;
    return DataTree(
      id: json['id'] as int,
      lat: lat,
      lon: lon,
      type: json['type'] as String?,
      heightM: (json['height'] as num?)?.toDouble(),
      dbhM: (json['dbh'] as num?)?.toDouble(),
      crownDiameterM: (json['crown_diameter_max'] as num?)?.toDouble(),
      hasModel: json['has_model'] as bool? ?? false,
      adopterCount: json['adopter_count'] as int? ?? 0,
      activity: json['activity'] as int? ?? 0,
      introduction: json['introduction'] as String?,
    );
  }

  final int id;
  final double lat;
  final double lon;

  /// Botanical name, e.g. "Tilia cordata".
  final String? type;
  final double? heightM;

  /// Trunk diameter at breast height.
  final double? dbhM;
  final double? crownDiameterM;
  final bool hasModel;

  /// How many users adopted this tree.
  final int adopterCount;

  /// Gifts, notes, care actions and messages ever left at this tree.
  final int activity;

  /// A few sentences in which the tree introduces itself.
  final String? introduction;
}

/// Loads [DataTree]s for the visible map area on demand.
///
/// The world is cut into fixed tiles of [tileDeg] degrees. The map calls
/// [request] with what it shows; every tile not loaded yet is fetched once with
/// a bounding-box query, so panning back never refetches and the full dataset
/// is never downloaded in one go.
class DataTreeStore extends ChangeNotifier {
  DataTreeStore(this.api);

  final ApiClient api;

  /// ~1.1 km north–south, ~0.75 km east–west in Munich.
  static const tileDeg = 0.01;

  /// Don't fetch when a view would need more tiles than this (zoomed far out).
  static const maxTilesPerRequest = 80;

  static const _retryAfter = Duration(seconds: 15);

  final Map<(int, int), List<DataTree>> _tiles = {};
  final Set<(int, int)> _loading = {};
  final Map<(int, int), DateTime> _failedAt = {};

  /// Number of tiles currently being fetched.
  int get loadingTiles => _loading.length;

  /// Makes sure the tiles covering the box are loaded or on their way.
  /// Safe to call from `build`: it never notifies synchronously.
  void request({
    required double south,
    required double west,
    required double north,
    required double east,
  }) {
    if (api.token == null) return; // /trees needs a login (guest mode: skip)
    final x0 = (west / tileDeg).floor(), x1 = (east / tileDeg).floor();
    final y0 = (south / tileDeg).floor(), y1 = (north / tileDeg).floor();
    if ((x1 - x0 + 1) * (y1 - y0 + 1) > maxTilesPerRequest) return;

    final now = DateTime.now();
    for (var x = x0; x <= x1; x++) {
      for (var y = y0; y <= y1; y++) {
        final key = (x, y);
        if (_tiles.containsKey(key) || _loading.contains(key)) continue;
        final failed = _failedAt[key];
        if (failed != null && now.difference(failed) < _retryAfter) continue;
        _load(key);
      }
    }
  }

  Future<void> _load((int, int) key) async {
    _loading.add(key);
    final (x, y) = key;
    try {
      final json = await api.treesInBox(
        south: y * tileDeg,
        west: x * tileDeg,
        north: (y + 1) * tileDeg,
        east: (x + 1) * tileDeg,
      );
      // Box edges are inclusive: keep each tree only in the tile it falls in.
      _tiles[key] = [
        for (final j in json)
          if (DataTree.fromJson(j) case final t?)
            if ((t.lon / tileDeg).floor() == x &&
                (t.lat / tileDeg).floor() == y)
              t,
      ];
      _failedAt.remove(key);
    } on ApiException {
      _failedAt[key] = DateTime.now();
    } finally {
      _loading.remove(key);
      notifyListeners();
    }
  }

  /// Loaded trees inside the box.
  List<DataTree> treesInBox({
    required double south,
    required double west,
    required double north,
    required double east,
  }) {
    final x0 = (west / tileDeg).floor(), x1 = (east / tileDeg).floor();
    final y0 = (south / tileDeg).floor(), y1 = (north / tileDeg).floor();
    final out = <DataTree>[];
    for (var x = x0; x <= x1; x++) {
      for (var y = y0; y <= y1; y++) {
        for (final t in _tiles[(x, y)] ?? const <DataTree>[]) {
          if (t.lat >= south &&
              t.lat <= north &&
              t.lon >= west &&
              t.lon <= east) {
            out.add(t);
          }
        }
      }
    }
    return out;
  }

  /// Drops everything loaded (e.g. after switching accounts).
  void clear() {
    _tiles.clear();
    _failedAt.clear();
    notifyListeners();
  }
}
