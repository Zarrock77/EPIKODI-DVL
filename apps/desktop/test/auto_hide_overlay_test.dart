import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/focus_navigation.dart';
import 'package:salon_desktop/player_page.dart';
import 'package:salon_desktop/theme.dart';

import 'player_overlay_test.dart' show Calls;

/// The player of the tests: [PlayerOverlay] in [AutoHideOverlay], on a page pushed over a « Library »
/// page, with the keys of the app. The widget tests run on a fake clock: `pump(duration)` moves it.
class Player {
  final calls = Calls();
  bool playing;
  bool loading = false;
  late StateSetter _setState;

  Player({this.playing = true});

  Future<void> open(
    WidgetTester tester, {
    bool screenReader = false,
    bool animationsOff = false,
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => FocusNavigation(
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              accessibleNavigation: screenReader,
              disableAnimations: animationsOff,
            ),
            child: child!,
          ),
        ),
        home: const Scaffold(body: Text('Library')),
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              backgroundColor: Colors.black,
              body: StatefulBuilder(
                builder: (context, setState) {
                  _setState = setState;
                  return AutoHideOverlay(
                    playing: playing,
                    loading: loading,
                    onPlayPause: () => calls.list.add('play'),
                    builder: (context, playFocus) =>
                        calls.overlay(playing: playing, playFocus: playFocus),
                  );
                },
              ),
            ),
          ),
        );
    await tester.pumpAndSettle();
  }

  Future<void> set(WidgetTester tester, {bool? playing, bool? loading}) async {
    _setState(() {
      this.playing = playing ?? this.playing;
      this.loading = loading ?? this.loading;
    });
    await settle(tester);
  }
}

/// Lets the fade and the focus change happen, without moving the clock much.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const DvlMotion().overlayFade);
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await settle(tester);
}

AnimatedOpacity fade(WidgetTester tester) => tester.widget<AnimatedOpacity>(
  find
      .descendant(
        of: find.byType(AutoHideOverlay),
        matching: find.byType(AnimatedOpacity),
      )
      .first,
);

bool shown(WidgetTester tester) => fade(tester).opacity == 1;

String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

const playPause = 'Play/Pause';
const hidden = 'Hidden overlay';

void main() {
  testWidgets('hides 5 s after the start while the video plays, with a fade', (
    tester,
  ) async {
    await Player().open(tester);
    expect(shown(tester), isTrue);
    expect(focused(), playPause);

    // Opening the page already moved the clock by its transition (less than a second).
    await tester.pump(const Duration(seconds: 4));
    expect(shown(tester), isTrue);
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);

    expect(shown(tester), isFalse);
    expect(fade(tester).duration, const Duration(milliseconds: 150));
    expect(focused(), hidden);
  }, semanticsEnabled: false);

  testWidgets('any key restarts the delay, also one the seek bar handles', (
    tester,
  ) async {
    final player = Player();
    await player.open(tester);

    await tester.pump(const Duration(seconds: 4));
    await press(tester, LogicalKeyboardKey.arrowUp); // to the seek bar
    await tester.pump(const Duration(seconds: 4));
    // The bar takes the key itself (the seek below shows it had the focus).
    await press(tester, LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(seconds: 4));
    expect(shown(tester), isTrue);
    expect(player.calls.list, ['seek 1:15']);

    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(shown(tester), isFalse);
  }, semanticsEnabled: false);

  testWidgets('visible, neither the arrows nor Tab reach the hidden node', (
    tester,
  ) async {
    final player = Player(playing: false); // paused: it stays visible
    await player.open(tester);

    await press(tester, LogicalKeyboardKey.arrowUp); // to the seek bar
    await press(tester, LogicalKeyboardKey.arrowUp); // nothing above it
    expect(focused(), isNot(hidden));
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(player.calls.list, ['seek 1:15']); // the bar still has the focus

    // Round the eight controls and back, from the seek bar.
    for (var i = 0; i < 9; i++) {
      await press(tester, LogicalKeyboardKey.tab);
      expect(focused(), isNot(hidden), reason: 'Tab ${i + 1}');
    }
    expect(shown(tester), isTrue);
  }, semanticsEnabled: false);

  testWidgets(
    'hidden, the first key only shows it, and Play/Pause gets the focus back',
    (tester) async {
      final player = Player();
      await player.open(tester);
      await press(
        tester,
        LogicalKeyboardKey.arrowUp,
      ); // the focus leaves Play/Pause
      await tester.pump(overlayHideDelay);
      await settle(tester);
      expect(shown(tester), isFalse);

      for (final key in [
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.keyM,
      ]) {
        await press(tester, key);
        expect(shown(tester), isTrue, reason: '$key');
        expect(focused(), playPause, reason: '$key');
        await tester.pump(overlayHideDelay);
        await settle(tester);
        expect(shown(tester), isFalse);
      }
      expect(player.calls.list, isEmpty); // no control was triggered
    },
    semanticsEnabled: false,
  );

  testWidgets('hidden, the Play/Pause key also plays or pauses', (
    tester,
  ) async {
    final player = Player();
    await player.open(tester);
    await tester.pump(overlayHideDelay);
    await settle(tester);

    await press(tester, LogicalKeyboardKey.mediaPlayPause);

    expect(player.calls.list, ['play']);
    expect(shown(tester), isTrue);
  }, semanticsEnabled: false);

  testWidgets(
    'stays while paused or loading, and comes back when the video pauses',
    (tester) async {
      final player = Player(playing: false);
      await player.open(tester);
      await tester.pump(overlayHideDelay * 2);
      expect(shown(tester), isTrue);

      await player.set(tester, playing: true, loading: true);
      await tester.pump(overlayHideDelay * 2);
      expect(shown(tester), isTrue);

      await player.set(tester, loading: false);
      await tester.pump(overlayHideDelay);
      await settle(tester);
      expect(shown(tester), isFalse);

      // A pause sent from the phone, say.
      await player.set(tester, playing: false);
      expect(shown(tester), isTrue);
      expect(focused(), playPause);
      await tester.pump(overlayHideDelay * 2);
      expect(shown(tester), isTrue);
    },
    semanticsEnabled: false,
  );

  for (final (name, screenReader, animationsOff, semantics) in [
    ('a screen reader is reported (Android, iOS)', true, false, false),
    // How a screen reader shows on Windows and Linux.
    ('an assistive technology turned semantics on', false, false, true),
    ('animations are turned off', false, true, false),
  ]) {
    testWidgets('never hides by itself when $name', (tester) async {
      await Player().open(
        tester,
        screenReader: screenReader,
        animationsOff: animationsOff,
      );

      await tester.pump(overlayHideDelay * 3);

      expect(shown(tester), isTrue);
    }, semanticsEnabled: semantics);
  }

  testWidgets('the first Back hides it, the second one leaves the player', (
    tester,
  ) async {
    await Player().open(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));

    await press(tester, LogicalKeyboardKey.escape);
    expect(shown(tester), isFalse);
    expect(navigator.canPop(), isTrue);

    await press(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(navigator.canPop(), isFalse);
    expect(find.text('Library'), findsOneWidget);
  });

  testWidgets(
    'with animations off, Back hides it at once; hidden, the screen reader is told how to show it',
    (tester) async {
      await Player().open(tester, screenReader: true, animationsOff: true);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(shown(tester), isFalse);
      expect(fade(tester).duration, Duration.zero);
      expect(
        tester.getSemantics(find.byType(AnimatedOpacity).first),
        isSemantics(label: AutoHideOverlay.hiddenLabel, isFocused: true),
      );
    },
  );

  testWidgets('hidden, a mouse move or a click only shows it', (tester) async {
    final player = Player();
    await player.open(tester);
    await tester.pump(overlayHideDelay);
    await settle(tester);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(960, 540));
    await mouse.moveTo(const Offset(970, 540));
    await settle(tester);
    expect(shown(tester), isTrue);

    await tester.pump(overlayHideDelay);
    await settle(tester);
    expect(shown(tester), isFalse);
    await tester.tapAt(tester.getCenter(find.byTooltip('Pause')));
    await settle(tester);
    expect(shown(tester), isTrue);
    expect(player.calls.list, isEmpty);
  }, semanticsEnabled: false);
}
