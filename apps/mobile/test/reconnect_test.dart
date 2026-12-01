import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/discovery.dart';
import 'package:salon_mobile/main.dart';
import 'package:salon_mobile/pairing_client.dart';
import 'package:salon_mobile/reconnect.dart';

import 'fakes.dart';

const _withId = DaemonEndpoint(
  name: 'Living room',
  host: '192.168.1.10',
  port: 8000,
  id: 'abc',
);
const _moved = DaemonEndpoint(
  name: 'Living room',
  host: '192.168.1.42',
  port: 8000,
  id: 'abc',
);
const _short = Duration(milliseconds: 50);

void main() {
  group('findLastDaemon', () {
    late FakeProbe probe;
    late FakeDiscovery discovery;

    setUp(() {
      probe = FakeProbe();
      discovery = FakeDiscovery();
    });

    Future<DaemonEndpoint?> find(DaemonEndpoint last) => findLastDaemon(
      last,
      probe: probe,
      discovery: discovery,
      timeout: _short,
    );

    test('the last address answers with the same id', () async {
      probe.ids['192.168.1.10:8000'] = 'abc';
      expect(await find(_withId), same(_withId));
    });

    test('a moved daemon is found by its id in the mDNS results', () async {
      final result = find(_withId);
      await Future<void>.delayed(Duration.zero);
      discovery.current.add([salon, _moved]);
      expect(await result, same(_moved));
      expect(discovery.current.hasListener, isFalse, reason: 'stopped');
    });

    test('another daemon at the last address is not taken for it', () async {
      probe.ids['192.168.1.10:8000'] = 'other';
      expect(await find(_withId), isNull);
    });

    test('without an id, the last address that answers is trusted', () async {
      probe.ids['192.168.1.10:8000'] = null;
      expect(await find(salon), same(salon));
      expect(discovery.streams, isEmpty, reason: 'mDNS cannot help');
    });

    test('without an id, an unreachable address gives up at once', () async {
      final watch = Stopwatch()..start();
      expect(await find(salon), isNull);
      expect(watch.elapsed, lessThan(_short));
    });

    test('nothing within the timeout gives null', () async {
      expect(await find(_withId), isNull);
    });
  });

  group('launch screen', () {
    late FakeDiscovery discovery;
    late FakeClient client;
    late FakeStore store;
    late FakeProbe probe;

    setUp(() {
      discovery = FakeDiscovery();
      client = FakeClient();
      store = FakeStore('device-token')..lastDaemon = salon;
      probe = FakeProbe();
    });

    Future<void> launch(WidgetTester tester) async {
      await tester.pumpWidget(
        RemoteApp(
          discovery: discovery,
          pairingClient: client,
          tokenStore: store,
          probe: probe,
          scanner: FakeScanner().call,
        ),
      );
      await tester.pump();
    }

    testWidgets('opens the remote of the last daemon when its token works', (
      tester,
    ) async {
      probe.ids['192.168.1.10:8000'] = null;
      await launch(tester);
      await tester.pumpAndSettle();

      expect(find.text('http://nas.local/videos'), findsOneWidget);
      expect(client.tokensUsed, ['device-token']);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('Searching'), findsOneWidget);
    });

    testWidgets('follows a daemon that moved and remembers its new address', (
      tester,
    ) async {
      store = FakeStore()
        ..tokens['abc'] = 'device-token'
        ..lastDaemon = _withId;
      await launch(tester);
      discovery.current.add([_moved]);
      await tester.pumpAndSettle();

      expect(find.text('http://nas.local/videos'), findsOneWidget);
      expect(store.lastDaemon, same(_moved));
    });

    testWidgets(
      'a refused token is deleted and the pairing form explains why',
      (tester) async {
        probe.ids['192.168.1.10:8000'] = null;
        client.sourcesFailure = PairingFailure.tokenRejected;
        await launch(tester);
        await tester.pumpAndSettle();

        expect(find.textContaining('no longer paired'), findsOneWidget);
        expect(find.text('Pairing code'), findsOneWidget);
        expect(store.tokens, isEmpty);
        expect(store.lastDaemon, isNull);
      },
    );

    testWidgets('a daemon not found shows the list, a message and a retry', (
      tester,
    ) async {
      store.lastDaemon = _withId;
      await launch(tester);
      expect(find.text('Connecting to Living room…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));

      expect(find.textContaining('Living room not found'), findsOneWidget);
      expect(find.textContaining('Searching'), findsOneWidget);
      final retry = find.widgetWithText(
        FilledButton,
        'Reconnect to Living room',
      );
      expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));

      probe.ids['192.168.1.10:8000'] = 'abc';
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(find.text('http://nas.local/videos'), findsOneWidget);
    });

    testWidgets('no daemon paired before goes straight to the list', (
      tester,
    ) async {
      store.lastDaemon = null;
      await tester.pumpWidget(
        RemoteApp(
          discovery: discovery,
          pairingClient: client,
          tokenStore: store,
          probe: probe,
        ),
      );
      await tester.pump();

      expect(find.textContaining('Searching'), findsOneWidget);
      expect(find.textContaining('not found'), findsNothing);
    });

    testWidgets('forgetting the media center goes back to the list for good', (
      tester,
    ) async {
      probe.ids['192.168.1.10:8000'] = null;
      await launch(tester);
      await tester.pumpAndSettle();

      final forget = find.text('Forget this media center');
      await tester.ensureVisible(forget);
      await tester.tap(forget);
      await tester.pumpAndSettle();

      expect(find.textContaining('Searching'), findsOneWidget);
      expect(store.tokens, isEmpty);
      expect(store.lastDaemon, isNull);
    });
  });
}
