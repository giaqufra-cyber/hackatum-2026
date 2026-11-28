import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/models.dart';
import 'package:frontend/data/store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'the gifts waiting on a tree hang from its crown in the model',
    () async {
      final store = RatschStore(simulateGps: false);
      final t = store.demoTree;
      final things =
          store.hangingFor(t.id).where((g) => g.item != null).toList()
            ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      expect(things, isNotEmpty);
      expect(store.hangingItemsFor(t.id), [
        for (final g in things) g.item!.name,
      ]);

      // Taking one takes it off the tree.
      store.take(things.first.id);
      expect(store.hangingItemsFor(t.id), hasLength(things.length - 1));

      // Hanging a new one puts it at the end (oldest first), at most 6.
      for (var i = 0; i < 8; i++) {
        store.give(
          treeId: t.id,
          tier: GiftTier.thing,
          note: 'Für dich',
          item: ThingItem.beer,
          shopId: t.shopIds.first,
        );
      }
      expect(store.hangingItemsFor(t.id), hasLength(6));

      final urls = <Uri>[];
      final api = ApiClient(
        client: MockClient((req) async {
          urls.add(req.url);
          return http.Response.bytes(Uint8List(4), 200);
        }),
      )..token = 'secret';
      await api.treeModel(5, gifts: ['brezn', 'coffee']);
      expect(urls.single.queryParameters, {'gifts': 'brezn,coffee'});
    },
  );
}
