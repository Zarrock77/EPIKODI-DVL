import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/discovery.dart';
import 'package:salon_mobile/main.dart';

import 'fakes.dart';

Future<FakeDiscovery> _pump(WidgetTester tester) async {
  final discovery = FakeDiscovery();
  await tester.pumpWidget(
    RemoteApp(
      discovery: discovery,
      pairingClient: FakeClient(),
      tokenStore: FakeStore(),
      probe: FakeProbe(),
    ),
  );
  await tester.pump(); // the launch screen finds no daemon paired before
  return discovery;
}

void main() {
  testWidgets('shows a searching message until a daemon is found', (
    tester,
  ) async {
    final discovery = await _pump(tester);
    expect(find.textContaining('Searching'), findsOneWidget);

    discovery.current.add([salon]);
    await tester.pump();

    expect(find.textContaining('Searching'), findsNothing);
    expect(find.text('Living room'), findsOneWidget);
    expect(find.text('192.168.1.10:8000'), findsOneWidget);
  });

  testWidgets('tapping a daemon opens its pairing page', (tester) async {
    final discovery = await _pump(tester);
    discovery.current.add([salon]);
    await tester.pump();

    await tester.tap(find.text('Living room'));
    await tester.pumpAndSettle();

    expect(find.text('Pairing code'), findsOneWidget);
  });

  testWidgets('a failed discovery can be retried', (tester) async {
    final discovery = await _pump(tester);
    discovery.current.addError(StateError('no wifi'));
    await tester.pump();
    expect(find.textContaining('network search failed'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();

    expect(discovery.streams, hasLength(2));
    expect(find.textContaining('network search failed'), findsNothing);
  });

  testWidgets('a daemon row is a labelled button of at least 48 dp', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final discovery = await _pump(tester);
    discovery.current.add([salon]);
    await tester.pump();

    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Open Living room, 192.168.1.10 port 8000'),
      ),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSize(find.byType(ListTile)).height,
      greaterThanOrEqualTo(48),
    );
    handle.dispose();
  });

  testWidgets('the retry and scan buttons are at least 48 dp', (tester) async {
    final discovery = await _pump(tester);
    discovery.current.addError(StateError('no wifi'));
    await tester.pump();

    for (final label in ['Retry', 'Scan the QR code']) {
      final size = tester.getSize(find.widgetWithText(FilledButton, label));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
  });

  test('parseAddress reads host or host:port and refuses the rest', () {
    expect(parseAddress('192.168.1.10:8000')?.port, 8000);
    expect(parseAddress(' 10.0.2.2 ')?.port, defaultPort);
    expect(parseAddress('salon.local:9000')?.host, 'salon.local');
    for (final bad in [
      '',
      ':8000',
      'host:0',
      'host:70000',
      'host:abc',
      'http://host:8000',
      'host/path',
      'user@host',
      'host?x=1',
    ]) {
      expect(parseAddress(bad), isNull, reason: bad);
    }
  });

  testWidgets('an address typed by hand opens the pairing page, even with no '
      'daemon found', (tester) async {
    await _pump(tester);
    expect(find.textContaining('Searching'), findsOneWidget);

    await tester.tap(find.text('Enter the address by hand'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '10.0.2.2:8000');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.text('Pairing code'), findsOneWidget);
    expect(find.text('10.0.2.2:8000'), findsWidgets);
  });

  testWidgets('a wrong address is refused in the dialog', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Enter the address by hand'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'http://nope');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Type an address'), findsOneWidget);
    expect(find.text('Pairing code'), findsNothing);
  });

  testWidgets('the manual entry stays when the discovery failed and is 48 dp', (
    tester,
  ) async {
    final discovery = await _pump(tester);
    discovery.current.addError(StateError('no wifi'));
    await tester.pump();

    final size = tester.getSize(find.byType(OutlinedButton));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  test('theme text colors reach 4.5:1 contrast', () {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.indigo);
    double ratio(Color a, Color b) {
      final (hi, lo) = (a.computeLuminance(), b.computeLuminance());
      return (hi > lo ? hi + 0.05 : lo + 0.05) /
          (hi > lo ? lo + 0.05 : hi + 0.05);
    }

    expect(ratio(scheme.onSurface, scheme.surface), greaterThanOrEqualTo(4.5));
    expect(
      ratio(scheme.onSurfaceVariant, scheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(ratio(scheme.onPrimary, scheme.primary), greaterThanOrEqualTo(4.5));
  });
}
