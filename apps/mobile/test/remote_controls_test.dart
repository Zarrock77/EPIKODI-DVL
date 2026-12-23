import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/daemon_session.dart';
import 'package:salon_mobile/haptics.dart';
import 'package:salon_mobile/screens/remote_controls.dart';
import 'package:salon_mobile/widgets/alert_box.dart';

import 'fakes.dart';

/// The bodies the daemon received on [path], in order.
List<Object?> _sent(FakeDaemon daemon, [String path = '/remote/key']) => [
  for (final request in daemon.requests)
    if (request.uri.path == path) request.data,
];

FakeDaemon _daemon() => FakeDaemon({
  for (final route in [
    'POST /remote/key',
    'POST /player/seek',
    'POST /player/volume',
  ])
    route: (_) => reply({'status': 'sent'}),
});

Future<void> _pump(WidgetTester tester, FakeDaemon daemon) async {
  final session = DaemonSession(salon, 'saved', httpAdapter: daemon);
  await tester.pumpWidget(
    themed(Scaffold(body: RemoteControls(session: session))),
  );
}

Finder _button(String name) => find.bySemanticsLabel(name);

Future<void> _tap(WidgetTester tester, String name) async {
  await tester.tap(_button(name));
  await tester.pumpAndSettle();
}

/// A daemon that keeps each key until [release] is completed.
class _SlowDaemon extends FakeDaemon {
  _SlowDaemon()
    : super({
        'POST /remote/key': (_) => reply({'status': 'sent'}),
      });

  Completer<void>? release = Completer<void>();

  @override
  Future<ResponseBody> fetch(options, requestStream, cancelFuture) async {
    final answer = super.fetch(options, requestStream, cancelFuture);
    answer.ignore(); // awaited below; an offline one would fail unhandled meanwhile
    await release?.future;
    return answer;
  }
}

void main() {
  testWidgets('each button of the pad sends its key', (tester) async {
    final handle = tester.ensureSemantics();
    final daemon = _daemon();
    await _pump(tester, daemon);

    for (final name in ['Up', 'Down', 'Left', 'Right', 'OK', 'Back', 'Home']) {
      await _tap(tester, name);
    }

    expect(_sent(daemon), [
      for (final key in ['up', 'down', 'left', 'right', 'ok', 'back', 'home'])
        {'key': key},
    ]);
    handle.dispose();
  });

  testWidgets('each playback button sends its command', (tester) async {
    final handle = tester.ensureSemantics();
    final daemon = _daemon();
    await _pump(tester, daemon);

    for (final name in [
      'Play or pause',
      'Back 10 seconds',
      'Forward 10 seconds',
      'Volume down',
      'Volume up',
    ]) {
      await tester.ensureVisible(_button(name));
      await _tap(tester, name);
    }

    expect(_sent(daemon), [
      {'key': 'play_pause'},
    ]);
    expect(_sent(daemon, '/player/seek'), [
      {'position_ms': null, 'delta_ms': -10000},
      {'position_ms': null, 'delta_ms': 10000},
    ]);
    expect(_sent(daemon, '/player/volume'), [
      {'level': null, 'delta': -5, 'muted': null},
      {'level': null, 'delta': 5, 'muted': null},
    ]);
    handle.dispose();
  });

  testWidgets('nothing playing and volume unknown say so', (tester) async {
    final handle = tester.ensureSemantics();
    final daemon = _daemon();
    daemon.routes['POST /player/seek'] = (_) => failure(409, 'nothing_playing');
    daemon.routes['POST /player/volume'] = (_) =>
        failure(409, 'volume_unknown');
    await _pump(tester, daemon);

    await tester.ensureVisible(_button('Forward 10 seconds'));
    await _tap(tester, 'Forward 10 seconds');
    expect(find.text('Nothing playing'), findsOneWidget);

    await tester.ensureVisible(_button('Volume up'));
    await _tap(tester, 'Volume up');
    expect(find.text('Volume unknown'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('every button vibrates once, and none with the setting off', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var vibrations = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') vibrations++;
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
      haptics.enabled.value = true;
    });
    await _pump(tester, _daemon());
    const names = [
      'Up',
      'Down',
      'Left',
      'Right',
      'OK',
      'Back',
      'Home',
      'Play or pause',
      'Back 10 seconds',
      'Forward 10 seconds',
      'Volume down',
      'Volume up',
    ];
    Future<void> pressAll() async {
      for (final name in names) {
        await tester.ensureVisible(_button(name));
        await _tap(tester, name);
      }
    }

    await pressAll();
    expect(vibrations, names.length);

    // A held arrow vibrates when the hold starts, not on each repeat.
    await tester.ensureVisible(_button('Up'));
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(tester.getCenter(_button('Up')));
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 4; i++) {
      await tester.pump(RemoteControls.repeatEvery);
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(vibrations, names.length + 1);

    haptics.enabled.value = false;
    await pressAll();
    expect(vibrations, names.length + 1);
    handle.dispose();
  });

  testWidgets('the playback buttons share a line on a 360 dp phone', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await _pump(tester, _daemon());

    final tops = {
      for (final name in [
        'Back 10 seconds',
        'Play or pause',
        'Forward 10 seconds',
      ])
        tester.getCenter(_button(name)).dy,
    };
    expect(tops, hasLength(1));
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('a failure is seen without scrolling and moves no button', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    final daemon = _daemon();
    daemon.routes['POST /remote/key'] = (_) =>
        failure(409, 'player_not_connected');
    await _pump(tester, daemon);
    final before = tester.getCenter(_button('OK'));

    await _tap(tester, 'OK');

    final alert = tester.getRect(find.byType(AlertBox));
    expect(alert.top, greaterThanOrEqualTo(0));
    expect(alert.bottom, lessThanOrEqualTo(640));
    expect(tester.getCenter(_button('OK')), before);
    handle.dispose();
  });

  testWidgets('a held arrow repeats until the finger lifts', (tester) async {
    final handle = tester.ensureSemantics();
    final daemon = _daemon();
    await _pump(tester, daemon);

    final finger = await tester.startGesture(tester.getCenter(_button('Down')));
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 8; i++) {
      await tester.pump(RemoteControls.repeatEvery);
    }
    await finger.up();
    await tester.pumpAndSettle();
    final held = _sent(daemon).length;
    await tester.pump(const Duration(seconds: 1));

    expect(held, inInclusiveRange(8, 10));
    expect(_sent(daemon).length, held);
    handle.dispose();
  });

  testWidgets('a held arrow piles up nothing while a press waits', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final daemon = _SlowDaemon();
    await _pump(tester, daemon);

    final finger = await tester.startGesture(tester.getCenter(_button('Down')));
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 4; i++) {
      await tester.pump(RemoteControls.repeatEvery);
    }
    await finger.up();
    daemon.release!.complete();
    await tester.pumpAndSettle();

    expect(_sent(daemon), [
      {'key': 'down'},
    ]);
    handle.dispose();
  });

  testWidgets('a held arrow stops when Android cancels the touch', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final daemon = _daemon();
    await _pump(tester, daemon);

    final finger = await tester.startGesture(tester.getCenter(_button('Up')));
    await tester.pump(const Duration(milliseconds: 500));
    await finger.cancel();
    await tester.pumpAndSettle();
    final sent = _sent(daemon).length;
    await tester.pump(const Duration(seconds: 1));

    expect(_sent(daemon).length, sent);
    handle.dispose();
  });

  testWidgets('a held arrow stops when the app leaves the front', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final daemon = _daemon();
    await _pump(tester, daemon);

    final finger = await tester.startGesture(tester.getCenter(_button('Up')));
    await tester.pump(const Duration(milliseconds: 500));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    final sent = _sent(daemon).length;
    await tester.pump(const Duration(seconds: 1));

    expect(_sent(daemon).length, sent);
    await finger.up();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    handle.dispose();
  });

  testWidgets('holding OK does not repeat', (tester) async {
    final handle = tester.ensureSemantics();
    final daemon = _daemon();
    await _pump(tester, daemon);

    final finger = await tester.startGesture(tester.getCenter(_button('OK')));
    await tester.pump(const Duration(seconds: 2));
    await finger.up();
    await tester.pumpAndSettle();

    expect(_sent(daemon).length, lessThanOrEqualTo(1));
    handle.dispose();
  });

  testWidgets('presses leave one at a time, in order', (tester) async {
    final handle = tester.ensureSemantics();
    final daemon = _SlowDaemon();
    await _pump(tester, daemon);

    await _tap(tester, 'Up');
    await _tap(tester, 'OK');
    expect(_sent(daemon), [
      {'key': 'up'},
    ]);

    daemon.release!.complete();
    daemon.release = null;
    await tester.pumpAndSettle();
    expect(_sent(daemon), [
      {'key': 'up'},
      {'key': 'ok'},
    ]);
    handle.dispose();
  });

  testWidgets('a press that waited too long is not sent', (tester) async {
    final handle = tester.ensureSemantics();
    final daemon = _SlowDaemon();
    await _pump(tester, daemon);

    await _tap(tester, 'Up');
    await _tap(tester, 'OK');
    await tester.pump(const Duration(seconds: 2));
    daemon.release!.complete();
    await tester.pumpAndSettle();

    expect(_sent(daemon), [
      {'key': 'up'},
    ]);
    handle.dispose();
  });

  testWidgets('one message, kept up to date, then gone', (tester) async {
    final handle = tester.ensureSemantics();
    final daemon = _daemon();
    await _pump(tester, daemon);
    final ok = daemon.routes['POST /remote/key']!;

    daemon.routes['POST /remote/key'] = (_) =>
        failure(409, 'player_not_connected');
    await _tap(tester, 'Up');
    await _tap(tester, 'Up');
    expect(find.text('No player'), findsOneWidget);

    daemon.offline = true;
    await _tap(tester, 'Up');
    expect(find.text('No player'), findsNothing);
    expect(find.text('No answer'), findsOneWidget);

    daemon.offline = false;
    daemon.routes['POST /remote/key'] = ok;
    await _tap(tester, 'Up');
    expect(find.text('No answer'), findsNothing);
    handle.dispose();
  });

  testWidgets('a press made during a failing one is dropped', (tester) async {
    final handle = tester.ensureSemantics();
    final daemon = _SlowDaemon()..offline = true;
    await _pump(tester, daemon);

    await _tap(tester, 'Up');
    await _tap(tester, 'OK');
    daemon.release!.complete();
    await tester.pumpAndSettle();

    expect(_sent(daemon), [
      {'key': 'up'},
    ]);
    handle.dispose();
  });
}
