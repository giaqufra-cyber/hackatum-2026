import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'store.dart';

/// Feeds the phone's real GPS position into [RatschStore].
///
/// Asks for location permission once, then streams fixes into
/// [RatschStore.updateGps]. If location is off, denied or unavailable, the
/// store keeps its demo position (and the demo walk / "I'm under the tree"
/// shortcuts stay usable).
class GpsTracker {
  GpsTracker(this.store);

  final RatschStore store;
  StreamSubscription<Position>? _sub;

  Future<void> start() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        store.setGpsUnavailable('Location services are off');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        store.setGpsUnavailable('Location permission denied');
        return;
      }

      // Show something right away, then follow the stream.
      final last = await Geolocator.getLastKnownPosition().catchError(
        (_) => null,
      );
      if (last != null) _onFix(last);

      _sub =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.best,
              distanceFilter: 2,
            ),
          ).listen(
            _onFix,
            onError: (Object e) {
              debugPrint('GPS error: $e');
              store.setGpsUnavailable('GPS signal lost');
            },
          );
    } catch (e) {
      debugPrint('GPS unavailable: $e');
      store.setGpsUnavailable('GPS unavailable');
    }
  }

  void _onFix(Position p) =>
      store.updateGps(p.latitude, p.longitude, accuracyM: p.accuracy);

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }
}
