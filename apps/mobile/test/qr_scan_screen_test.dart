import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/pairing_uri.dart';
import 'package:salon_mobile/screens/discovery_screen.dart';
import 'package:salon_mobile/screens/pairing_screen.dart';
import 'package:salon_mobile/screens/remote_shell.dart';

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
    late FakeDaemon daemon;
    late FakeStore store;

    Future<void> pumpDiscovery(WidgetTester tester) async {
      // A phone (ui-spec 9): the square camera preview leaves room for the messages.
      tester.view
        ..physicalSize = const Size(390 * 3, 844 * 3)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      scanner = FakeScanner();
      daemon = FakeDaemon();
      store = FakeStore();
      await tester.pumpWidget(
        themed(
          DiscoveryScreen(
            discovery: FakeDiscovery(),
            connector: connector(daemon, store),
            scanner: scanner.call,
          ),
        ),
      );
      await tester.tap(find.text('Scan the QR code'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'a scanned code fills the form, then pairing opens the remote',
      (tester) async {
        await pumpDiscovery(tester);
        expect(find.bySemanticsLabel('Camera preview'), findsOneWidget);

        await scanner.read(tester, _valid);

        expect(find.text('192.168.1.20:8123'), findsOneWidget);
        expect(find.textContaining('QR code read'), findsOneWidget);
        expect(find.text('123456'), findsOneWidget);
        bool posted() => daemon.requests.any((r) => r.method == 'POST');
        expect(posted(), isFalse, reason: 'the user checks the address');

        await tester.tap(find.text('Pair'));
        await tester.pumpAndSettle();

        final pair = daemon.requests.firstWhere((r) => r.method == 'POST');
        expect(pair.uri.authority, '192.168.1.20:8123');
        expect(pair.data, {'code': '123456', 'device_name': 'My phone'});
        expect(store.tokens['192.168.1.20:8123'], 'device-token');
        expect(find.byType(RemoteShell), findsOneWidget);
      },
    );

    testWidgets(
      'a QR code of another version shows a message and keeps the typed path',
      (tester) async {
        await pumpDiscovery(tester);

        await scanner.read(tester, _valid.replaceFirst('v=1', 'v=2'));
        expect(find.textContaining('newer version of DVL'), findsOneWidget);

        await scanner.read(tester, 'hello');
        expect(
          find.textContaining('not a DVL pairing QR code'),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Type the code instead'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Type the code instead'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Searching'), findsOneWidget);
      },
    );

    testWidgets('a refused code after a scan shows the usual message', (
      tester,
    ) async {
      await pumpDiscovery(tester);
      daemon.routes['POST /pair'] = (_) => failure(401, 'unauthorized');
      await scanner.read(tester, _valid);
      await tester.tap(find.text('Pair'));
      await tester.pumpAndSettle();

      expect(find.text('Code refused'), findsOneWidget);
    });

    testWidgets('the pairing form can scan too, for another daemon', (
      tester,
    ) async {
      final scanner = FakeScanner();
      await tester.pumpWidget(
        themed(
          PairingScreen(
            daemon: salon,
            connector: connector(FakeDaemon(), FakeStore()),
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
