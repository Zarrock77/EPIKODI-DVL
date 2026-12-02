import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/app_error.dart';
import 'package:salon_mobile/screens/pairing_screen.dart';
import 'package:salon_mobile/screens/remote_shell.dart';

import 'fakes.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeDaemon daemon,
  FakeStore store, {
  AppError? notice,
}) async {
  await tester.pumpWidget(
    themed(
      PairingScreen(
        daemon: salon,
        connector: connector(daemon, store),
        notice: notice,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester, String code) async {
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Pairing code'),
    code,
  );
  await tester.tap(find.text('Pair'));
  await tester.pumpAndSettle();
}

List<String> _routes(FakeDaemon daemon) => [
  for (final r in daemon.requests) '${r.method} ${r.uri.path}',
];

void main() {
  testWidgets('without token: pairs, stores the token, opens the remote', (
    tester,
  ) async {
    final daemon = FakeDaemon();
    final store = FakeStore();
    await _pump(tester, daemon, store);

    await _submit(tester, '123456');

    expect(daemon.requests.firstWhere((r) => r.method == 'POST').data, {
      'code': '123456',
      'device_name': 'My phone',
    });
    expect(store.tokens[salon.baseUrl.authority], 'device-token');
    // GET /health: no token by address, then the id after pairing; this daemon gives none.
    expect(_routes(daemon), [
      'GET /health',
      'POST /pair',
      'GET /health',
      'GET /sources',
    ]);
    expect(find.byType(RemoteShell), findsOneWidget);
  });

  testWidgets('a stored token skips pairing', (tester) async {
    final daemon = FakeDaemon();
    await _pump(tester, daemon, FakeStore('saved'));

    expect(_routes(daemon), ['GET /sources']);
    expect(daemon.requests.single.headers['Authorization'], 'Bearer saved');
    expect(find.byType(RemoteShell), findsOneWidget);
  });

  testWidgets('a malformed code is rejected without calling the daemon', (
    tester,
  ) async {
    final daemon = FakeDaemon();
    await _pump(tester, daemon, FakeStore());

    await _submit(tester, '12');

    expect(find.text('The code has 6 digits.'), findsOneWidget);
    expect(_routes(daemon), isNot(contains('POST /pair')));
  });

  testWidgets('a refused code shows a clear message and stores nothing', (
    tester,
  ) async {
    final store = FakeStore();
    final daemon = FakeDaemon({
      'POST /pair': (_) => failure(401, 'unauthorized'),
    });
    await _pump(tester, daemon, store);

    await _submit(tester, '123456');

    expect(find.text('Code refused'), findsOneWidget);
    expect(store.tokens, isEmpty);
    expect(find.text('Pair'), findsOneWidget);
  });

  testWidgets('the form shows the address to compare with the TV', (
    tester,
  ) async {
    await _pump(tester, FakeDaemon(), FakeStore());

    expect(find.text('192.168.1.10:8000'), findsOneWidget);
    expect(find.textContaining('Compare this address'), findsOneWidget);
  });

  testWidgets('a blocked pairing says so, with the delay when known', (
    tester,
  ) async {
    final store = FakeStore();
    var headers = {'retry-after': '300'};
    final daemon = FakeDaemon({
      'POST /pair': (_) => failure(429, 'too_many_attempts', headers: headers),
    });
    await _pump(tester, daemon, store);

    await _submit(tester, '123456');
    expect(find.textContaining('blocked for about 5 minutes'), findsOneWidget);
    expect(store.tokens, isEmpty);

    headers = {};
    await _submit(tester, '123456');
    expect(find.textContaining('blocked for a few minutes'), findsOneWidget);
  });

  testWidgets('an unreachable daemon shows a message while pairing', (
    tester,
  ) async {
    await _pump(tester, FakeDaemon()..offline = true, FakeStore());

    await _submit(tester, '123456');

    expect(find.textContaining('does not answer'), findsOneWidget);
    expect(find.text('Pair'), findsOneWidget);
  });

  testWidgets('a revoked token is dropped and sends back to pairing', (
    tester,
  ) async {
    final store = FakeStore('revoked');
    final daemon = FakeDaemon({
      'GET /sources': (_) => failure(401, 'unauthorized'),
    });
    await _pump(tester, daemon, store);

    expect(store.tokens, isEmpty);
    expect(find.textContaining('no longer paired'), findsOneWidget);
    expect(find.text('Pair'), findsOneWidget);
  });

  testWidgets('an unreachable daemon keeps the token and can be retried', (
    tester,
  ) async {
    final daemon = FakeDaemon()..offline = true;
    final store = FakeStore('saved');
    await _pump(tester, daemon, store);
    expect(find.textContaining('does not answer'), findsOneWidget);
    expect(store.tokens, isNotEmpty);

    daemon.offline = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.byType(RemoteShell), findsOneWidget);
  });

  testWidgets('a notice is shown above the form', (tester) async {
    await _pump(
      tester,
      FakeDaemon(),
      FakeStore(),
      notice: const AppError(AppErrorKind.unauthorized),
    );

    expect(find.text('Not paired any more'), findsOneWidget);
    expect(find.textContaining('no longer paired'), findsOneWidget);
  });

  testWidgets('fields are labelled and the targets are at least 48 dp', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, FakeDaemon(), FakeStore());

    expect(find.bySemanticsLabel('Pairing code'), findsOneWidget);
    expect(find.bySemanticsLabel('Device name'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      final field = find.byType(TextFormField).at(i);
      expect(tester.getSize(field).height, greaterThanOrEqualTo(48));
    }
    for (final label in ['Pair', 'Scan the QR code']) {
      final button = tester.getSize(find.widgetWithText(FilledButton, label));
      expect(button.width, greaterThanOrEqualTo(48));
      expect(button.height, greaterThanOrEqualTo(48));
    }
    handle.dispose();
  });
}
