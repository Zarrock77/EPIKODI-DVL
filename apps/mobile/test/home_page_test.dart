import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/discovery.dart';
import 'package:salon_mobile/health_client.dart';
import 'package:salon_mobile/main.dart';

const _salon = DaemonEndpoint(
  name: 'Living room',
  host: '192.168.1.10',
  port: 8000,
);

class FakeDiscovery implements DaemonDiscovery {
  final streams = <StreamController<List<DaemonEndpoint>>>[];

  StreamController<List<DaemonEndpoint>> get current => streams.last;

  @override
  Stream<List<DaemonEndpoint>> daemons() {
    final controller = StreamController<List<DaemonEndpoint>>();
    streams.add(controller);
    return controller.stream;
  }
}

class FakeHealth implements HealthClient {
  FakeHealth(this.answer);

  final Future<String> Function() answer;
  final asked = <DaemonEndpoint>[];

  @override
  Future<String> health(DaemonEndpoint daemon) {
    asked.add(daemon);
    return answer();
  }
}

Future<(FakeDiscovery, FakeHealth)> _pump(
  WidgetTester tester,
  FakeHealth health,
) async {
  final discovery = FakeDiscovery();
  await tester.pumpWidget(
    RemoteApp(discovery: discovery, healthClient: health),
  );
  return (discovery, health);
}

void main() {
  testWidgets('shows a searching message until a daemon is found', (
    tester,
  ) async {
    final (discovery, _) = await _pump(tester, FakeHealth(() async => 'ok'));
    expect(find.textContaining('Searching'), findsOneWidget);

    discovery.current.add([_salon]);
    await tester.pump();

    expect(find.textContaining('Searching'), findsNothing);
    expect(find.text('Living room'), findsOneWidget);
    expect(find.text('192.168.1.10:8000'), findsOneWidget);
  });

  testWidgets('tapping a daemon calls /health and shows the status', (
    tester,
  ) async {
    final (discovery, health) = await _pump(
      tester,
      FakeHealth(() async => 'ok'),
    );
    discovery.current.add([_salon]);
    await tester.pump();

    await tester.tap(find.text('Living room'));
    await tester.pump();

    expect(health.asked.single.baseUrl, Uri.parse('http://192.168.1.10:8000'));
    expect(find.text('Living room: status ok'), findsOneWidget);
  });

  testWidgets('shows the error when the daemon is unreachable', (tester) async {
    final (discovery, _) = await _pump(
      tester,
      FakeHealth(
        () async => throw HealthException('The daemon is unreachable.'),
      ),
    );
    discovery.current.add([_salon]);
    await tester.pump();

    await tester.tap(find.text('Living room'));
    await tester.pump();

    expect(
      find.text('Living room: The daemon is unreachable.'),
      findsOneWidget,
    );
  });

  testWidgets('a failed discovery can be retried', (tester) async {
    final (discovery, _) = await _pump(tester, FakeHealth(() async => 'ok'));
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
    final (discovery, _) = await _pump(tester, FakeHealth(() async => 'ok'));
    discovery.current.add([_salon]);
    await tester.pump();

    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Check Living room, 192.168.1.10 port 8000'),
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
    final (discovery, _) = await _pump(tester, FakeHealth(() async => 'ok'));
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
