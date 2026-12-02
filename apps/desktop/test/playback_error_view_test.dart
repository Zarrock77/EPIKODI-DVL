import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/main.dart' show appTheme;
import 'package:salon_desktop/playback_failure.dart';
import 'package:salon_desktop/player_page.dart';

import 'daemon_gate_test.dart' show contrast;
import 'player_overlay_test.dart' show Calls, hasFocus;
import 'semantics_check.dart';

const back = 'Back to the library';
const failure = PlaybackFailure.notFound;

/// The announcements sent to the screen reader, with their data (`message`, `assertiveness`).
List<Map<Object?, Object?>> listenToAnnouncements(WidgetTester tester) {
  final announced = <Map<Object?, Object?>>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (m) async {
      if (m['type'] == 'announce') {
        announced.add(m['data'] as Map<Object?, Object?>);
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

/// [child] full screen on the 1920 × 1080 canvas, on the black of the player, in the app theme.
Future<void> showOnPlayer(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme,
      home: Scaffold(backgroundColor: Colors.black, body: child),
    ),
  );
  await tester.pump();
}

Color textColor(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(find.text(text)).text.style!.color!;

void main() {
  testWidgets(
    'says what happened and what to do, with the alert icon, and announces it at once',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = listenToAnnouncements(tester);
      await showOnPlayer(
        tester,
        PlaybackErrorView(failure: failure, onBack: () {}),
      );

      expect(find.text(failure.advice), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(
        tester.getSemantics(find.text(failure.title)),
        isSemantics(label: failure.title, isHeader: true),
      );
      expect(announced, hasLength(1));
      expect(
        announced.single['message'],
        '${failure.title}. ${failure.advice}',
      );
      expect(announced.single['assertiveness'], Assertiveness.assertive.index);
      expectReadableFocus(tester);
      semantics.dispose();
    },
  );

  testWidgets('Back to the library has the focus and leaves', (tester) async {
    final left = <String>[];
    await showOnPlayer(
      tester,
      PlaybackErrorView(failure: failure, onBack: () => left.add('back')),
    );

    expect(hasFocus(tester, find.text(back)), isTrue);
    expect(
      tester.getSemantics(find.text(back)),
      isSemantics(label: back, isButton: true, isFocused: true),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(left, ['back']);
  });

  testWidgets(
    'the focus goes to Back to the library when the error replaces the overlay',
    (tester) async {
      PlaybackFailure? shown;
      late StateSetter setShown;
      await showOnPlayer(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            setShown = setState;
            return shown == null
                ? Calls().overlay()
                : PlaybackErrorView(failure: shown!, onBack: () {});
          },
        ),
      );
      expect(hasFocus(tester, find.byTooltip('Play')), isTrue);

      setShown(() => shown = PlaybackFailure.unsupported);
      await tester.pump();

      expect(hasFocus(tester, find.text(back)), isTrue);
    },
  );

  testWidgets('its texts and its edge are readable in the app theme', (
    tester,
  ) async {
    await showOnPlayer(
      tester,
      PlaybackErrorView(failure: failure, onBack: () {}),
    );
    final box =
        tester
                .widget<Container>(
                  find
                      .ancestor(
                        of: find.text(failure.title),
                        matching: find.byType(Container),
                      )
                      .first,
                )
                .decoration!
            as BoxDecoration;

    for (final text in [failure.title, failure.advice]) {
      expect(
        contrast(textColor(tester, text), box.color!),
        greaterThanOrEqualTo(4.5),
      );
    }
    // 3:1 for the edge of the box against the black of the player.
    expect(
      contrast(box.border!.top.color, Colors.black),
      greaterThanOrEqualTo(3),
    );
  });
}
