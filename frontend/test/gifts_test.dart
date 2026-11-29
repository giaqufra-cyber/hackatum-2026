import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/geo.dart';
import 'package:frontend/data/models.dart';
import 'package:frontend/data/store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Next to the mock shop "Bäckerei Brezenglück" (s1).
Map<String, dynamic> _tree(int id) => {
  'id': id,
  'latitude': 48.1497,
  'longitude': 11.5695,
  'type': 'Fagus sylvatica',
  'adopter_count': 1,
};

Map<String, dynamic> _gift({
  String? note,
  Map<String, dynamic>? claim,
  bool mine = false,
}) => {
  'id': 7,
  'tree_id': 5,
  'tier': 'thing',
  'author_username': 'alice',
  'anonymous': false,
  'mine': mine,
  'note': note,
  'item': 'brezn',
  'shop_id': 's1',
  'price_cents': 150,
  'care': null,
  'report': null,
  'has_photo': false,
  'created_at': '2026-11-28T09:00:00Z',
  'claim': claim,
};

Map<String, dynamic> _claim({String? code, String? redeemedAt}) => {
  'code': code,
  'mine': code != null,
  'created_at': '2026-11-28T10:00:00Z',
  'expires_at': '2099-01-01T00:00:00Z',
  'redeemed_at': redeemedAt,
};

void main() {
  test('backend trees store gifts, claims and redemptions', () async {
    final requests = <String>[];
    final bodies = <String, Map<String, dynamic>>{};
    var hung = false;
    final client = MockClient((req) async {
      final key = '${req.method} ${req.url.path}';
      requests.add(key);
      if (req.body.isNotEmpty) bodies[key] = jsonDecode(req.body);
      return switch (key) {
        'GET /trees/5' => http.Response(jsonEncode(_tree(5)), 200),
        'GET /trees/5/gifts' => http.Response(
          jsonEncode([if (hung) _gift()]),
          200,
        ),
        'POST /trees/5/gifts' => () {
          hung = true;
          return http.Response(
            jsonEncode(_gift(note: 'Für dich', mine: true)),
            201,
          );
        }(),
        'POST /gifts/7/claim' => http.Response(
          jsonEncode({
            ..._claim(code: 'RB-ABC-DEF'),
            'gift': _gift(note: 'Für dich'),
          }),
          201,
        ),
        'POST /claims/redeem' => http.Response(
          jsonEncode(
            bodies[key]!['code'] == 'rb abc def'
                ? {
                    'status': 'ok',
                    'claim': {
                      ..._claim(
                        code: 'RB-ABC-DEF',
                        redeemedAt: '2026-11-28T10:05:00Z',
                      ),
                      'gift': _gift(),
                    },
                  }
                : {'status': 'unknown', 'claim': null},
          ),
          200,
        ),
        _ => http.Response('<p>Not found</p>', 404),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await store.syncAdoption(5);
    final t = store.tree('T-5');
    store.moveUser(LatLon(t.lat, t.lon)); // gifts are hung and taken there
    expect(t.hasPartner, isTrue);
    expect(store.hasRemoteGifts(t), isTrue);

    // Hang a Brezn: it is stored on the backend.
    final before = store.ornaments(t);
    final gift = await store.give(
      treeId: t.id,
      tier: GiftTier.thing,
      note: '  Für dich ',
      item: ThingItem.brezn,
      shopId: 's1',
    );
    expect(bodies['POST /trees/5/gifts'], {
      'tier': 'thing',
      'note': 'Für dich',
      'anonymous': false,
      'item': 'brezn',
      'shop_id': 's1',
      'lat': t.lat, // where you hung it: at the tree
      'lon': t.lon,
    });
    expect(gift.backendId, 7);
    expect(gift.author, store.me);
    expect(store.ornaments(t), before + 1);

    // Reloading the tree keeps one copy; the note is sealed for others.
    await store.loadGifts(t.id);
    expect(store.hangingFor(t.id).map((g) => g.backendId), [7]);
    expect(store.hangingFor(t.id).single.note, '');

    // Take it: the code and the note come from the backend.
    final claim = await store.take(store.hangingFor(t.id).single.id);
    expect(claim.code, 'RB-ABC-DEF');
    expect(claim.gift.note, 'Für dich');
    expect(store.hangingFor(t.id), isEmpty);
    expect(store.claimCooldownLeft, isNotNull);

    // The shop redeems it; the open ticket notices.
    final (status, redeemed) = await store.redeem('rb abc def', 's1');
    expect(status, RedeemStatus.ok);
    expect(redeemed!.gift.item, ThingItem.brezn);
    expect(claim.redeemed, isTrue);
    expect((await store.redeem('RB-ZZZ-ZZZ', 's1')).$1, RedeemStatus.unknown);
    expect(requests.where((r) => r == 'POST /claims/redeem').length, 2);
  });

  test('a gift someone else took first disappears', () async {
    var taken = false;
    final client = MockClient((req) async {
      return switch ('${req.method} ${req.url.path}') {
        'GET /trees/5' => http.Response(jsonEncode(_tree(5)), 200),
        'GET /trees/5/gifts' => http.Response(
          jsonEncode([_gift(claim: taken ? _claim() : null)]),
          200,
        ),
        'POST /gifts/7/claim' => () {
          taken = true;
          return http.Response('<p>This gift was already taken</p>', 409);
        }(),
        _ => http.Response('<p>Not found</p>', 404),
      };
    });
    final api = ApiClient(client: client)..token = 'secret';
    final store = RatschStore(simulateGps: false, remote: DataTreeStore(api));
    await store.syncAdoption(5);
    await store.loadGifts('T-5');
    final g = store.hangingFor('T-5').single;
    final at = store.tree('T-5');
    store.moveUser(LatLon(at.lat, at.lon)); // taking needs you at the tree
    await expectLater(
      store.take(g.id),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          'This gift was already taken',
        ),
      ),
    );
    expect(store.hangingFor('T-5'), isEmpty);
    expect(store.claimCooldownLeft, isNull);
  });
}
