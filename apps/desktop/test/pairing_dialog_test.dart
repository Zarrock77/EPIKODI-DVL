import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/pairing_dialog.dart';

import 'fake_client.dart' show FakeClient, useTvScreen;
import 'semantics_check.dart';

Future<void> openDialog(WidgetTester tester, FakeClient client) async {
  useTvScreen(
    tester,
  ); // the dialog has the measures of the TV canvas (ui-spec D4)
  await tester.pumpWidget(MaterialApp(home: PairingDialog(client: client)));
  await tester.pump();
}

String? qrData(WidgetTester tester) {
  final qr = find.byType(PairingQr);
  return qr.evaluate().isEmpty ? null : tester.widget<PairingQr>(qr).data;
}

void main() {
  testWidgets(
    'shows the QR code of the daemon answer, renews it with the code and hides it at expiry',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openDialog(tester, FakeClient());

      expect(
        qrData(tester),
        'mediad://pair?v=1&host=192.168.1.10&port=8000&code=123451',
      );
      expect(
        find.bySemanticsLabel(RegExp('^QR code for the phone app')),
        findsOneWidget,
      );
      expect(find.text('1 2 3 4 5 1'), findsOneWidget);
      expectReadableFocus(tester);

      await tester.pump(const Duration(seconds: 120));
      expect(qrData(tester), isNull);
      expect(find.text('Expired'), findsOneWidget);
      expectReadableFocus(tester); // with « New code »

      await tester.tap(find.text('New code'));
      await tester.pump();
      expect(
        qrData(tester),
        'mediad://pair?v=1&host=192.168.1.10&port=8000&code=123452',
      );
      semantics.dispose();
    },
  );

  testWidgets(
    'a daemon on loopback only gets a sentence instead of the QR code, and the code stays',
    (tester) async {
      await openDialog(tester, FakeClient()..loopbackOnly = true);

      expect(qrData(tester), isNull);
      expect(
        find.textContaining('it only listens on this computer'),
        findsOneWidget,
      );
      expect(find.textContaining('MEDIAD_HOST=0.0.0.0'), findsOneWidget);
      expect(find.text('1 2 3 4 5 1'), findsOneWidget);
    },
  );

  testWidgets(
    'shows the code, counts down, and offers a new code once it expired',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openDialog(tester, FakeClient());

      expect(find.text('1 2 3 4 5 1'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Pairing code: 1 2 3 4 5 1'),
        findsOneWidget,
      );
      expect(find.text('Valid for 120 s'), findsOneWidget);
      expect(find.text('Daemon address: 192.168.1.10:8000'), findsOneWidget);
      expect(find.text('New code'), findsNothing);

      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Valid for 115 s'), findsOneWidget);

      await tester.pump(const Duration(seconds: 115));
      expect(find.text('Expired'), findsOneWidget);
      expect(find.bySemanticsLabel('The code has expired'), findsOneWidget);

      await tester.tap(find.text('New code'));
      await tester.pump();
      expect(find.text('1 2 3 4 5 2'), findsOneWidget);
      expect(find.text('Valid for 120 s'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets('announces the code when it appears, as the focus is on Close', (
    tester,
  ) async {
    final announced = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (m) async {
        if (m['type'] == 'announce') {
          announced.add(m['data']['message'] as String);
        }
      },
    );
    addTearDown(
      () => messenger.setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility,
        null,
      ),
    );

    await openDialog(tester, FakeClient());

    expect(announced, ['Pairing code: 1 2 3 4 5 1']);
  });

  testWidgets(
    'shows the reason when the daemon refuses, and New code asks again',
    (tester) async {
      final client = FakeClient(
        pairingError: 'The daemon refused the local token.',
      );
      await openDialog(tester, client);

      expect(find.textContaining('refused the local token'), findsOneWidget);

      client.pairingError = null;
      await tester.tap(find.text('New code'));
      await tester.pump();
      expect(find.text('1 2 3 4 5 1'), findsOneWidget);
    },
  );

  testWidgets('Close has the focus at start and closes the dialog', (
    tester,
  ) async {
    useTvScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => PairingDialog(client: FakeClient()),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump();

    expect(Focus.of(tester.element(find.text('Close'))).hasFocus, isTrue);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(PairingDialog), findsNothing);
  });
}
