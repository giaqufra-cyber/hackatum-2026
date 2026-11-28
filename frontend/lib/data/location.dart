import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'store.dart';

/// Feeds the phone's real GPS position into [RatschStore].
///
/// Asks for location permission, then streams fixes into
/// [RatschStore.updateGps]. If location is off, denied or unavailable, the
/// store keeps its demo position. [RatschStore.requestGps] (the "back to you"
/// button) calls [start] again: it gets a fresh fix, or retries from scratch
/// if GPS isn't running (e.g. location was switched on in the meantime).
class GpsTracker {
  GpsTracker(this.store) {
    store.requestGps = start;
  }

  final RatschStore store;
  StreamSubscription<Position>? _sub;
  Future<void>? _starting;

  Future<void> start() =>
      _starting ??= _start().whenComplete(() => _starting = null);

  Future<void> _start() async {
    try {
      if (_sub != null && store.gpsLive) {
        // Already following: just get where the phone is right now.
        _onFix(
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.best,
              timeLimit: Duration(seconds: 10),
            ),
          ),
        );
        return;
      }
      await stop();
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
      if (!store.gpsLive) store.setGpsUnavailable('GPS unavailable');
    }
  }

  void _onFix(Position p) =>
      store.updateGps(p.latitude, p.longitude, accuracyM: p.accuracy);

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }
}
