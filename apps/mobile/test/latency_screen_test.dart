import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/daemon_session.dart';
import 'package:salon_mobile/dev/latency_screen.dart';

import 'fakes.dart';

/// A daemon whose player follows pause and resume, unless [stuck]; no player when [playing] is null.
class _Player {
  _Player({this.playing = true, this.stuck = false});

  bool? playing;
  bool stuck;

  FakeDaemon daemon() => FakeDaemon({
    'GET /player': (_) => reply({
      'connected': playing != null,
      'state': playing == null ? null : {'playing': playing},
    }),
    'POST /player/pause': (_) => _set(false),
    'POST /player/resume': (_) => _set(true),
  });

  ResponseBody _set(bool value) {
    if (playing == null) return failure(409, 'player_not_connected');
    if (!stuck) playing = value;
    return reply({'status': 'sent'});
  }
}

Future<void> _pump(
  WidgetTester tester,
  FakeDaemon daemon, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  await tester.pumpWidget(
    themed(
      LatencyScreen(
        session: DaemonSession(salon, 'saved', httpAdapter: daemon),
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
    final player = _Player();
    await _pump(tester, player.daemon());
    await _start(tester);

    // 3 runs from "playing": pause, resume, pause.
    expect(player.playing, isFalse);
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
    await _pump(tester, _Player(stuck: true).daemon(), timeout: Duration.zero);
    await _start(tester);

    expect(find.text('Failures 3'), findsOneWidget);
    expect(find.textContaining('Above the 200 ms target'), findsOneWidget);
    expect(find.textContaining('Median'), findsNothing);
  });

  testWidgets('no player connected stops with a message', (tester) async {
    await _pump(tester, _Player(playing: null).daemon());
    await _start(tester);

    expect(find.textContaining('No player is connected'), findsOneWidget);
    expect(find.text('Copy results'), findsNothing);
  });

  testWidgets('a player with nothing open asks to start a video', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeDaemon({
        'GET /player': (_) => reply({'connected': true, 'state': null}),
      }),
    );
    await _start(tester);

    expect(find.text('Nothing playing'), findsOneWidget);
    expect(find.textContaining('start a video'), findsOneWidget);
    expect(find.textContaining('No player is connected'), findsNothing);
  });

  testWidgets('a network error ends the benchmark with a message', (
    tester,
  ) async {
    await _pump(tester, _Player().daemon()..offline = true);
    await _start(tester);

    expect(find.textContaining('does not answer'), findsOneWidget);
  });

  testWidgets('the start button is at least 48 dp', (tester) async {
    await _pump(tester, _Player().daemon());
    expect(
      tester.getSize(find.widgetWithText(FilledButton, 'Start')).height,
      greaterThanOrEqualTo(48),
    );
  });
}
