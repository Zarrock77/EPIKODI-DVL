import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/daemon_page.dart';
import 'package:salon_mobile/pairing_client.dart';

import 'fakes.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeClient client,
  FakeStore store,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: DaemonPage(daemon: salon, client: client, store: store),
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

void main() {
  testWidgets('without token: pairs, stores the token, shows the sources', (
    tester,
  ) async {
    final client = FakeClient();
    final store = FakeStore();
    await _pump(tester, client, store);

    await _submit(tester, '123456');

    expect(client.paired, [('123456', 'My phone')]);
    expect(store.tokens[salon.baseUrl.authority], 'device-token');
    expect(client.tokensUsed, ['device-token']);
    expect(find.text('http://nas.local/videos'), findsOneWidget);
  });

  testWidgets('a stored token skips pairing', (tester) async {
    final client = FakeClient();
    await _pump(tester, client, FakeStore('saved'));

    expect(client.paired, isEmpty);
    expect(client.tokensUsed, ['saved']);
    expect(find.text('http://nas.local/videos'), findsOneWidget);
  });

  testWidgets('a malformed code is rejected without calling the daemon', (
    tester,
  ) async {
    final client = FakeClient();
    await _pump(tester, client, FakeStore());

    await _submit(tester, '12');

    expect(find.text('The code has 6 digits.'), findsOneWidget);
    expect(client.paired, isEmpty);
  });

  testWidgets('a refused code shows a clear message and stores nothing', (
    tester,
  ) async {
    final store = FakeStore();
    final client = FakeClient(pairFailure: PairingFailure.codeRefused);
    await _pump(tester, client, store);

    await _submit(tester, '123456');

    expect(find.textContaining('wrong, expired'), findsOneWidget);
    expect(store.tokens, isEmpty);
  });

  testWidgets('the form shows the daemon address and the comparison hint', (
    tester,
  ) async {
    await _pump(tester, FakeClient(), FakeStore());

    expect(find.text('192.168.1.10:8000'), findsOneWidget);
    expect(find.textContaining('Compare this address'), findsOneWidget);
  });

  testWidgets('a blocked pairing says so, with the delay when known', (
    tester,
  ) async {
    final store = FakeStore();
    final client = FakeClient(
      pairFailure: PairingFailure.blocked,
      pairRetryAfter: const Duration(seconds: 300),
    );
    await _pump(tester, client, store);

    await _submit(tester, '123456');
    expect(find.textContaining('blocked for about 5 minutes'), findsOneWidget);
    expect(store.tokens, isEmpty);

    client.pairRetryAfter = null;
    await _submit(tester, '123456');
    expect(find.textContaining('blocked for a few minutes'), findsOneWidget);
  });

  testWidgets('an unreachable daemon shows a message while pairing', (
    tester,
  ) async {
    final client = FakeClient(pairFailure: PairingFailure.unavailable);
    await _pump(tester, client, FakeStore());

    await _submit(tester, '123456');

    expect(find.textContaining('unreachable'), findsOneWidget);
  });

  testWidgets('a revoked token is dropped and sends back to pairing', (
    tester,
  ) async {
    final store = FakeStore('revoked');
    final client = FakeClient(sourcesFailure: PairingFailure.tokenRejected);
    await _pump(tester, client, store);

    expect(store.tokens, isEmpty);
    expect(find.textContaining('no longer paired'), findsOneWidget);
    expect(find.text('Pair'), findsOneWidget);
  });

  testWidgets('a failing sources call keeps the token and can be refreshed', (
    tester,
  ) async {
    final client = FakeClient(sourcesFailure: PairingFailure.unavailable);
    final store = FakeStore('saved');
    await _pump(tester, client, store);
    expect(find.textContaining('unreachable'), findsOneWidget);
    expect(store.tokens, isNotEmpty);

    client.sourcesFailure = null;
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();

    expect(find.text('http://nas.local/videos'), findsOneWidget);
  });

  testWidgets('fields are labelled and the targets are at least 48 dp', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, FakeClient(), FakeStore());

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

  test('the error color reaches 4.5:1 on the surface', () {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.indigo);
    final a = scheme.error.computeLuminance();
    final b = scheme.surface.computeLuminance();
    final ratio = (a > b ? a + 0.05 : b + 0.05) / (a > b ? b + 0.05 : a + 0.05);
    expect(ratio, greaterThanOrEqualTo(4.5));
  });
}
