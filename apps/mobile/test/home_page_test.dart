import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/main.dart';

import 'fakes.dart';

Future<FakeDiscovery> _pump(WidgetTester tester) async {
  final discovery = FakeDiscovery();
  await tester.pumpWidget(
    RemoteApp(
      discovery: discovery,
      pairingClient: FakeClient(),
      tokenStore: FakeStore(),
    ),
  );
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

  testWidgets('the retry button is at least 48 dp', (tester) async {
    final discovery = await _pump(tester);
    discovery.current.addError(StateError('no wifi'));
    await tester.pump();

    final size = tester.getSize(find.byType(FilledButton));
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
