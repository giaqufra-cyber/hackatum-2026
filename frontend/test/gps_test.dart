import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/geo.dart';
import 'package:frontend/data/store.dart';

/// Where the store puts the user, comparable.
(double, double) at(RatschStore s) => (s.userLocation.lat, s.userLocation.lon);

void main() {
  test('GPS: a fix in Garching (north of the city) is used', () {
    final store = RatschStore();
    store.updateGps(48.2627, 11.6683, accuracyM: 4);
    expect(store.gpsLive, isTrue);
    expect(at(store), (48.2627, 11.6683));
  });

  test('GPS: a fix far outside the map keeps the demo position', () {
    final store = RatschStore();
    final before = store.userLocation;
    store.updateGps(52.52, 13.40); // Berlin
    expect(store.gpsLive, isFalse);
    expect(at(store), (before.lat, before.lon));
  });

  test('GPS: a debug teleport holds until "back to you"', () async {
    final store = RatschStore();
    var asked = 0;
    store.requestGps = () async => asked++;
    store.updateGps(48.2627, 11.6683);

    store
      ..startDemoPosition()
      ..moveUser(const LatLon(48.15, 11.57));
    store.updateGps(48.2628, 11.6684); // ignored while teleported
    expect(at(store), (48.15, 11.57));
    expect(store.gpsLive, isFalse);

    await store.resumeGps();
    expect(store.gpsLive, isTrue);
    expect(at(store), (48.2628, 11.6684));
    expect(asked, 1); // and a fresh fix was requested

    store.updateGps(48.2630, 11.6690); // following again
    expect(at(store), (48.2630, 11.6690));
  });
}
