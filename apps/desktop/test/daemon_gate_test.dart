import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/daemon_gate.dart';
import 'package:salon_desktop/main.dart';

/// A launcher that fails with the next scripted message, then succeeds once they are used up.
class FakeLauncher {
  FakeLauncher([this.failures = const []]);

  final List<String> failures;
  int starts = 0;

  Future<void> ensureRunning() async {
    starts++;
    if (starts <= failures.length) {
      throw DaemonException(failures[starts - 1]);
    }
  }
}

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

List<String> recordAnnouncements(WidgetTester tester) {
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
  return announced;
}

Widget gate(FakeLauncher launcher, {VoidCallback? onQuit}) => MaterialApp(
  home: DaemonGate(
    start: launcher.ensureRunning,
    onQuit: onQuit ?? () {},
    builder: (_) => const Text('Library'),
  ),
);

void main() {
  testWidgets('a startup screen shows while the daemon starts, then the app', (
    tester,
  ) async {
    final started = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: DaemonGate(
          start: () => started.future,
          builder: (_) => const Text('Library'),
        ),
      ),
    );

    expect(find.textContaining('Starting the daemon'), findsOneWidget);
    expect(find.text('Library'), findsNothing);

    started.complete();
    await tester.pump();

    expect(find.text('Library'), findsOneWidget);
  });

  // The messages of DaemonLauncher for each case (see daemon_launcher_test.dart).
  const cases = {
    'not found': 'The daemon program cannot be found or run (uv): not found.',
    'exits at once': 'The daemon refused one of its settings and stopped. It said: "bad port".',
    'no answer': 'The daemon did not answer within 30 s.',
    'token refused': 'A daemon is already running at http://127.0.0.1:8000 and refuses the local token of this app.',
  };
  for (final MapEntry(key: name, value: message) in cases.entries) {
    testWidgets('$name: its message, announced, with Retry focused', (
      tester,
    ) async {
      final announced = recordAnnouncements(tester);
      await tester.pumpWidget(
        SalonApp(
          client: HttpDaemonClient('http://127.0.0.1:1'), // never called
          start: FakeLauncher([message]).ensureRunning,
        ),
      );
      await tester.pump();

      expect(find.text('The daemon is not available'), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      expect(announced, [message]);
      final focused = FocusManager.instance.primaryFocus!.context!;
      expect(focused.findAncestorWidgetOfExactType<FilledButton>(), isNotNull);
      expect(find.text('Quit'), findsOneWidget);

      // 4.5:1 for the texts against the screen background, in the app theme.
      final background = tester
          .widget<Material>(
            find
                .descendant(
                  of: find.byType(Scaffold),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color!;
      for (final text in [message, 'The daemon is not available']) {
        final color = tester
            .renderObject<RenderParagraph>(find.text(text))
            .text
            .style!
            .color!;
        expect(contrast(color, background), greaterThanOrEqualTo(4.5));
      }
    });
  }

  testWidgets('Retry starts again without restarting the app', (tester) async {
    final launcher = FakeLauncher(['first', 'second']);
    await tester.pumpWidget(gate(launcher));
    await tester.pump();
    expect(find.text('first'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // Retry has the focus
    await tester.pump();
    expect(find.text('second'), findsOneWidget);
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(focused.findAncestorWidgetOfExactType<FilledButton>(), isNotNull);

    await tester.tap(find.text('Retry'));
    await tester.pump();

    expect(launcher.starts, 3);
    expect(find.text('Library'), findsOneWidget);
  });

  testWidgets('Quit is reached with the arrows and Enter', (tester) async {
    var quit = false;
    await tester.pumpWidget(
      gate(FakeLauncher(['down']), onQuit: () => quit = true),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);

    expect(quit, isTrue);
  });
}
