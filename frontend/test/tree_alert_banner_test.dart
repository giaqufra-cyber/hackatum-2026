import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/api.dart';
import 'package:frontend/data/data_trees.dart';
import 'package:frontend/data/geo.dart';
import 'package:frontend/data/store.dart';
import 'package:frontend/widgets/tree_alert_banner.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('opt-in demo movement triggers alerts on the adopted tree', (
    tester,
  ) async {
    final confirmations = <Object?>[];
    final api = ApiClient(
      client: MockClient((request) async {
        if (request.url.path == '/notifications/nearby/seen') {
          confirmations.add(jsonDecode(request.body));
        }
        return switch (request.url.path) {
          '/trees/5' => http.Response(
            '{"id":5,"latitude":48.14,"longitude":11.57}',
            200,
          ),
          '/notifications/unread-count' => http.Response(
            '{"unread_count":0}',
            200,
          ),
          '/trees/5/gifts' => http.Response('[]', 200),
          '/notifications/nearby' => http.Response(
            '[{"id":7,"type":"new_note","title":"Community note","body":"Kind words."},'
            '{"id":7,"type":"new_message","title":"Message waiting","body":"A hello."},'
            '{"id":8,"type":"new_message","title":"Message waiting","body":"Another hello."}]',
            200,
          ),
          '/notifications/nearby/seen' => http.Response('', 204),
          _ => throw StateError('Unexpected request: ${request.url}'),
        };
      }),
    )..token = 'demo';
    final store = RatschStore(
      allowSimulatedAlerts: true,
      remote: DataTreeStore(api),
    );
    await store.syncAdoption(5);
    store.startDemoPosition();
    store.moveUser(const LatLon(48.16, 11.57));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TreeAlertBanner(store: store, onOpenTree: () {}),
        ),
      ),
    );
    expect(find.text('A little news from your tree'), findsNothing);
    store.moveUser(const LatLon(48.14, 11.57));
    await tester.pumpAndSettle();
    expect(find.text('A little news from your tree'), findsOneWidget);
    expect(
      find.text(
        'There’s a message just for you. Kind words are hanging for the community.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('2 new messages'), findsNothing);
    expect(confirmations, [
      {
        'ids': [7, 8],
        'note_ids': [7],
      },
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  testWidgets('only live GPS at the adopted tree delivers an alert', (
    tester,
  ) async {
    final deliveries = <Map<String, dynamic>>[];
    final confirmations = <Object?>[];
    final firstFetch = Completer<void>();
    final navigator = GlobalKey<NavigatorState>();
    var openedTree = false;
    String? pendingBody = 'Alice wrote to you.';
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/trees/5':
          return http.Response(
            jsonEncode({'id': 5, 'latitude': 48.14, 'longitude': 11.57}),
            200,
          );
        case '/notifications/unread-count':
          return http.Response('{"unread_count":0}', 200);
        case '/notifications/nearby':
          expect(request.method, 'POST');
          expect(request.headers['authorization'], 'Bearer demo');
          deliveries.add(jsonDecode(request.body) as Map<String, dynamic>);
          if (deliveries.length == 1) await firstFetch.future;
          return http.Response(
            jsonEncode([
              if (pendingBody != null)
                {
                  'id': 7,
                  'type': 'new_message',
                  'title': 'Message waiting',
                  'body': pendingBody,
                },
            ]),
            200,
          );
        case '/notifications/nearby/seen':
          expect(find.text(pendingBody!), findsOneWidget);
          confirmations.add(jsonDecode(request.body));
          pendingBody = null;
          return http.Response('', 204);
        default:
          throw StateError('Unexpected request: ${request.url}');
      }
    });
    var now = DateTime.utc(2026, 11, 28, 12);
    final store = RatschStore(
      clock: () => now,
      remote: DataTreeStore(ApiClient(client: client)..token = 'demo'),
    );
    await store.syncAdoption(5);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Scaffold(
          body: TreeAlertBanner(
            store: store,
            onOpenTree: () => openedTree = true,
          ),
        ),
      ),
    );
    store.updateGps(48.16, 11.57, accuracyM: 5);
    await tester.pump();
    expect(deliveries, isEmpty);
    store.startDemoPosition();
    store.updateGps(48.14, 11.57, accuracyM: 5);
    await tester.pump();
    expect(deliveries, isEmpty);
    await store.resumeGps();
    store.updateGps(48.14, 11.57, accuracyM: 60);
    await tester.pump();
    expect(deliveries, isEmpty);
    store.updateGps(48.14, 11.57, accuracyM: 5, cached: true);
    await tester.pump();
    expect(deliveries, isEmpty);
    store.updateGps(48.16, 11.57, accuracyM: 5);
    await tester.pump();
    now = now.add(const Duration(seconds: 6));
    store.refreshGps = () async {
      store.updateGps(48.14, 11.57, accuracyM: 5);
    };
    store.updateGps(48.14, 11.57, accuracyM: 5);
    store.setGpsUnavailable('Temporary GPS interruption');
    await tester.pumpAndSettle();
    expect(deliveries, [
      {'tree_id': 5, 'lat': 48.14, 'lon': 11.57},
    ]);
    unawaited(
      navigator.currentState!.push<void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(body: Text('Other screen')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    firstFetch.complete();
    await tester.pumpAndSettle();
    expect(confirmations, isEmpty);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Alice wrote to you.'), findsOneWidget);
    expect(confirmations, [
      {
        'ids': [7],
      },
    ]);
    await tester.tap(find.text('Message waiting'));
    await tester.pumpAndSettle();
    expect(openedTree, isTrue);
    expect(find.text('Message waiting'), findsNothing);

    now = now.add(const Duration(seconds: 6));
    store.updateGps(48.14, 11.57, accuracyM: 5);
    await tester.pumpAndSettle();
    expect(find.text('Message waiting'), findsNothing);
    expect(confirmations, hasLength(1));

    // Deleting the old message and receiving a new one can reuse its alert ID.
    pendingBody = 'Bob wrote to you.';
    now = now.add(const Duration(seconds: 6));
    store.updateGps(48.14, 11.57, accuracyM: 5);
    await tester.pumpAndSettle();
    expect(find.text('Bob wrote to you.'), findsOneWidget);
    expect(confirmations, hasLength(2));

    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
}
