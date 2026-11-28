import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('a code that ran out unredeemed frees the gift and the week', () async {
    var time = DateTime(2026, 11, 28, 16, 20);
    final store = RatschStore(simulateGps: false, clock: () => time);
    final t = store.demoTree;
    final gift = store.hangingFor(t.id).firstWhere((g) => g.item != null);

    await store.take(gift.id);
    expect(store.hangingFor(t.id), isNot(contains(gift)));
    expect(store.claimCooldownLeft, isNotNull);
    await expectLater(
      store.take(store.hangingFor(t.id).firstWhere((g) => g.item != null).id),
      throwsStateError,
    );

    time = time.add(const Duration(minutes: 31)); // never shown at the shop
    expect(store.claimCooldownLeft, isNull);
    expect(store.hangingFor(t.id), contains(gift));
    await store.take(gift.id); // anyone may take it again, you too
    expect(store.claimCooldownLeft, isNotNull);

    // Redeemed, it counts for the whole week
    store.myLastClaim!.redeemedAt = time;
    time = time.add(const Duration(days: 3));
    expect(store.claimCooldownLeft, isNotNull);
  });

  test('switching users forgets the gift the last one took', () async {
    final store = RatschStore(simulateGps: false);
    final t = store.demoTree;
    await store.take(
      store.hangingFor(t.id).firstWhere((g) => g.item != null).id,
    );
    expect(store.claimCooldownLeft, isNotNull);
    store.forgetUser();
    expect(store.claimCooldownLeft, isNull);
    expect(store.myLastClaim, isNull);
  });

  test('without a claim on the server, none is kept on the phone', () async {
    final api = ApiClient(
      client: MockClient((req) async {
        if (req.url.path == '/me/claims') return http.Response('[]', 200);
        return http.Response(jsonEncode([]), 200);
      }),
    )..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    store.lastClaimAt = store.now; // left over on this phone
    await store.syncClaims();
    expect(store.claimCooldownLeft, isNull);
  });
}
