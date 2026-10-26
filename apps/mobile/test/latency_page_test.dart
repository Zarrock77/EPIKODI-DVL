import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/latency_page.dart';
import 'package:salon_mobile/pairing_client.dart';

import 'fakes.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeClient client, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatencyPage(
        daemon: salon,
        client: client,
        store: FakeStore('saved'),
        runs: 3,
        runTimeout: timeout,
      ),
    ),
  );
}

Future<void> _start(WidgetTester tester) async {
  await tester.tap(find.text('Start'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('runs the benchmark, shows the stats and copies them', (
    tester,
  ) async {
    final client = FakeClient();
    await _pump(tester, client);
    await _start(tester);

    // 3 runs from "playing": pause, resume, pause.
    expect(client.playing, isFalse);
    expect(find.text('Finished: 3 of 3 runs'), findsOneWidget);
    expect(find.textContaining('Within the 200 ms target'), findsOneWidget);
    expect(find.text('Failures 0'), findsOneWidget);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.tap(find.text('Copy results'));
    await tester.pumpAndSettle();
    expect(copied, contains('Runs: 3, failures: 0'));
  });

  testWidgets('a player that never reacts counts as failures', (tester) async {
    await _pump(tester, FakeClient(stuck: true), timeout: Duration.zero);
    await _start(tester);

    expect(find.text('Failures 3'), findsOneWidget);
    expect(find.textContaining('Above the 200 ms target'), findsOneWidget);
    expect(find.textContaining('Median'), findsNothing);
  });

  testWidgets('no player connected stops with a message', (tester) async {
    await _pump(tester, FakeClient(playing: null));
    await _start(tester);

    expect(find.textContaining('No player is connected'), findsOneWidget);
    expect(find.text('Copy results'), findsNothing);
  });

  testWidgets('a network error ends the benchmark with a message', (
    tester,
  ) async {
    await _pump(tester, FakeClient(playerFailure: PairingFailure.unavailable));
    await _start(tester);

    expect(find.textContaining('unreachable'), findsOneWidget);
  });

  testWidgets('the start button is at least 48 dp', (tester) async {
    await _pump(tester, FakeClient());
    expect(
      tester.getSize(find.widgetWithText(FilledButton, 'Start')).height,
      greaterThanOrEqualTo(48),
    );
  });
}
