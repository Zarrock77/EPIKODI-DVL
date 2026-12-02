import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/discovery.dart';
import 'package:salon_mobile/connection/reconnect.dart';
import 'package:salon_mobile/main.dart';
import 'package:salon_mobile/screens/remote_shell.dart';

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
    // The id each address answers on GET /health; an address missing here does not answer.
    late Map<String, String?> ids;
    late FakeDiscovery discovery;

    setUp(() {
      ids = {};
      discovery = FakeDiscovery();
    });

    Future<DaemonEndpoint?> find(DaemonEndpoint last) => findLastDaemon(
      last,
      daemonId: (daemon) async => ids.containsKey(daemon.host)
          ? ids[daemon.host]
          : throw StateError('unreachable'),
      discovery: discovery,
      timeout: _short,
    );

    test('the last address answers with the same id', () async {
      ids['192.168.1.10'] = 'abc';
      expect(await find(_withId), same(_withId));
    });

    test('a moved daemon is found by its id in the mDNS results', () async {
      final result = find(_withId);
      await Future<void>.delayed(Duration.zero);
      discovery.current.add([salon, _moved]);
      expect(await result, same(_moved));
    });

    test('another daemon at the last address is not taken for it', () async {
      ids['192.168.1.10'] = 'other';
      expect(await find(_withId), isNull);
    });

    test('without an id, the last address that answers is trusted', () async {
      ids['192.168.1.10'] = null;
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
    late FakeDaemon daemon;
    late FakeStore store;
    // Hosts that answer GET /health, and the id they give (none by default: an older daemon).
    late Set<String> up;
    late Map<String, String> ids;

    setUp(() {
      discovery = FakeDiscovery();
      up = {};
      ids = {};
      daemon = FakeDaemon({
        'GET /health': (options) => up.contains(options.uri.host)
            ? reply({'status': 'ok', 'daemon_id': ids[options.uri.host]})
            : throw DioException.connectionError(
                requestOptions: options,
                reason: 'offline',
              ),
      });
      store = FakeStore('saved')..lastDaemon = salon;
    });

    Future<void> launch(WidgetTester tester) async {
      await tester.pumpWidget(
        RemoteApp(
          discovery: discovery,
          connector: connector(daemon, store),
          scanner: FakeScanner().call,
        ),
      );
      await tester.pump();
    }

    testWidgets('opens the remote of the last daemon when its token works', (
      tester,
    ) async {
      up.add('192.168.1.10');
      await launch(tester);
      await tester.pumpAndSettle();

      expect(find.byType(RemoteShell), findsOneWidget);
      expect(daemon.requests.last.headers['Authorization'], 'Bearer saved');

      // The system back button: the list is under the remote.
      Navigator.of(tester.element(find.byType(RemoteShell))).pop();
      await tester.pumpAndSettle();
      expect(find.textContaining('Searching'), findsOneWidget);
    });

    testWidgets('follows a daemon that moved and remembers its new address', (
      tester,
    ) async {
      store = FakeStore()
        ..tokens['abc'] = 'saved'
        ..lastDaemon = _withId;
      await launch(tester);
      discovery.current.add([_moved]);
      await tester.pumpAndSettle();

      expect(find.byType(RemoteShell), findsOneWidget);
      expect(daemon.requests.last.uri.host, '192.168.1.42');
      expect(store.lastDaemon, same(_moved));
    });

    testWidgets(
      'a refused token is deleted and the pairing form explains why',
      (tester) async {
        up.add('192.168.1.10');
        daemon.routes['GET /sources'] = (_) => failure(401, 'unauthorized');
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

      up.add('192.168.1.10');
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(find.byType(RemoteShell), findsOneWidget);
    });

    testWidgets('a daemon paired before ids learns its id at launch', (
      tester,
    ) async {
      // Stored by an older version of the app: by host:port, no id.
      up.add('192.168.1.10');
      ids['192.168.1.10'] = 'abc';
      await launch(tester);
      await tester.pumpAndSettle();

      expect(find.byType(RemoteShell), findsOneWidget);
      expect(store.tokens, {'abc': 'saved'});
      expect(store.lastDaemon?.id, 'abc');
    });

    testWidgets('no daemon paired before goes straight to the list', (
      tester,
    ) async {
      store.lastDaemon = null;
      await launch(tester);

      expect(find.textContaining('Searching'), findsOneWidget);
      expect(find.textContaining('not found'), findsNothing);
      expect(daemon.requests, isEmpty);
    });

    testWidgets('forgetting the media center goes back to the list for good', (
      tester,
    ) async {
      up.add('192.168.1.10');
      await launch(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forget this media center'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Searching'), findsOneWidget);
      expect(store.tokens, isEmpty);
      expect(store.lastDaemon, isNull);
    });
  });
}
