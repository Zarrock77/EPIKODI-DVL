import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/daemon_page.dart';
import 'package:salon_mobile/home_page.dart';
import 'package:salon_mobile/pairing_client.dart';
import 'package:salon_mobile/qr_scan.dart';

import 'fakes.dart';

const _valid = 'mediad://pair?v=1&host=192.168.1.20&port=8123&code=123456';

void main() {
  group('parsePairingUri', () {
    test('reads the daemon and the code of a version 1 URI', () {
      final invite = parsePairingUri(' $_valid ');
      expect(invite.daemon.host, '192.168.1.20');
      expect(invite.daemon.port, 8123);
      expect(invite.code, '123456');
    });

    test('tells another version apart', () {
      expect(
        () => parsePairingUri(_valid.replaceFirst('v=1', 'v=2')),
        throwsA(
          isA<PairingUriException>().having(
            (e) => e.otherVersion,
            'otherVersion',
            true,
          ),
        ),
      );
    });

    for (final text in [
      'https://pair?v=1&host=192.168.1.20&port=8123&code=123456',
      'mediad://other?v=1&host=192.168.1.20&port=8123&code=123456',
      'mediad://pair?host=192.168.1.20&port=8123&code=123456',
      'mediad://pair?v=1&port=8123&code=123456',
      'mediad://pair?v=1&host=192.168.1.20&code=123456',
      'mediad://pair?v=1&host=192.168.1.20&port=8123',
      'mediad://pair?v=1&host=192.168.1.20&port=8123&code=12345',
      'mediad://pair?v=1&host=192.168.1.20&port=99999&code=123456',
      'mediad://pair?v=1&host=a/b&port=8123&code=123456',
      'hello',
    ]) {
      test('refuses $text', () {
        expect(
          () => parsePairingUri(text),
          throwsA(
            isA<PairingUriException>().having(
              (e) => e.otherVersion,
              'otherVersion',
              false,
            ),
          ),
        );
      });
    }
  });

  group('scan flow', () {
    late FakeScanner scanner;
    late FakeClient client;
    late FakeStore store;

    Future<void> pumpHome(WidgetTester tester) async {
      scanner = FakeScanner();
      client = FakeClient();
      store = FakeStore();
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            discovery: FakeDiscovery(),
            pairingClient: client,
            tokenStore: store,
            scanner: scanner.call,
          ),
        ),
      );
      await tester.tap(find.text('Scan the QR code'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'a scanned code fills the form, then pairing opens the sources',
      (tester) async {
        await pumpHome(tester);
        expect(find.text('Camera preview'), findsNothing);
        expect(find.bySemanticsLabel('Camera preview'), findsOneWidget);

        await scanner.read(tester, _valid);

        expect(find.text('192.168.1.20:8123'), findsOneWidget);
        expect(find.textContaining('QR code read'), findsOneWidget);
        expect(find.text('123456'), findsOneWidget);
        expect(
          client.paired,
          isEmpty,
          reason: 'the user checks the address first',
        );

        await tester.tap(find.text('Pair'));
        await tester.pumpAndSettle();

        expect(client.paired, [('123456', 'My phone')]);
        expect(store.tokens['192.168.1.20:8123'], 'device-token');
        expect(find.text('http://nas.local/videos'), findsOneWidget);
      },
    );

    testWidgets(
      'a QR code of another version shows a message and keeps the typed path',
      (tester) async {
        await pumpHome(tester);

        await scanner.read(tester, _valid.replaceFirst('v=1', 'v=2'));
        expect(find.textContaining('newer version of DVL'), findsOneWidget);

        await scanner.read(tester, 'hello');
        expect(
          find.textContaining('not a DVL pairing QR code'),
          findsOneWidget,
        );

        await tester.tap(find.text('Type the code instead'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Searching'), findsOneWidget);
      },
    );

    testWidgets('a refused code after a scan shows the usual message', (
      tester,
    ) async {
      await pumpHome(tester);
      client.pairFailure = PairingFailure.codeRefused;
      await scanner.read(tester, _valid);
      await tester.tap(find.text('Pair'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Code refused'), findsOneWidget);
    });

    testWidgets('the pairing form can scan too, for another daemon', (
      tester,
    ) async {
      final scanner = FakeScanner();
      await tester.pumpWidget(
        MaterialApp(
          home: DaemonPage(
            daemon: salon,
            client: FakeClient(),
            store: FakeStore(),
            scanner: scanner.call,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('192.168.1.10:8000'), findsOneWidget);

      await tester.ensureVisible(find.text('Scan the QR code'));
      await tester.tap(find.text('Scan the QR code'));
      await tester.pumpAndSettle();
      await scanner.read(tester, _valid);

      expect(find.text('192.168.1.20:8123'), findsOneWidget);
      expect(find.text('123456'), findsOneWidget);
    });
  });
}
