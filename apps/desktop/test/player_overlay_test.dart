import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/player_page.dart';
import 'package:salon_desktop/subtitle_style.dart';
import 'package:salon_desktop/theme.dart';

import 'semantics_check.dart';

/// What the overlay asked for, in order: `play`, `seek 1:05`, `volume 85`, `mute`, `tracks`, `back`.
class Calls {
  final list = <String>[];

  PlayerOverlay overlay({
    bool playing = false,
    Duration position = const Duration(seconds: 65),
    Duration duration = const Duration(minutes: 90),
    int volume = 80,
    bool muted = false,
    FocusNode? playFocus,
    VoidCallback? onTracks,
  }) => PlayerOverlay(
    playFocus: playFocus,
    title: 'Big Buck Bunny',
    playing: playing,
    position: position,
    duration: duration,
    volume: volume,
    muted: muted,
    onPlayPause: () => list.add('play'),
    onSeek: (to) => list.add('seek ${formatPlayerTime(to)}'),
    onVolume: (level) => list.add('volume $level'),
    onMute: () => list.add('mute'),
    onTracks: onTracks ?? () => list.add('tracks'),
    onBack: () => list.add('back'),
  );
}

Future<void> show(WidgetTester tester, PlayerOverlay overlay) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: overlay)));
  await tester.pump();
}

/// The messages sent to the screen reader by `SemanticsService.sendAnnouncement`.
List<String> listenToAnnouncements(WidgetTester tester) {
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

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

/// Whether the focused control is the one [finder] points to: its tooltip or semantics are above
/// its focus node, its text below.
bool hasFocus(WidgetTester tester, Finder finder) {
  final focus = FocusManager.instance.primaryFocus?.context as Element?;
  if (focus == null) return false;
  final target = tester.element(finder);
  bool isAbove(Element upper, Element lower) {
    var found = false;
    lower.visitAncestorElements((element) => !(found = element == upper));
    return found;
  }

  return focus == target || isAbove(target, focus) || isAbove(focus, target);
}

Finder seekBar() => find.bySemanticsLabel('Position');

void main() {
  testWidgets(
    'shows the title, the times, the volume and the matching action',
    (tester) async {
      final calls = Calls();
      await show(tester, calls.overlay());

      expect(find.text('Big Buck Bunny'), findsOneWidget);
      expect(find.text('1:05'), findsOneWidget); // elapsed
      expect(find.text('-1:28:55'), findsOneWidget); // remaining
      expect(find.text('80 %'), findsOneWidget);
      expect(find.byTooltip('Play'), findsOneWidget);
      expect(find.byTooltip('Mute'), findsOneWidget);
      expect(find.byIcon(Icons.volume_up), findsOneWidget); // the state

      await show(tester, calls.overlay(playing: true, muted: true));
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(find.text('Muted'), findsOneWidget); // written, not only an icon
      expect(find.byTooltip('Sound on'), findsOneWidget);
      expect(find.byIcon(Icons.volume_off), findsOneWidget);
    },
  );

  testWidgets('each control calls back and is named for the screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final calls = Calls();
    await show(tester, calls.overlay());
    expectReadableFocus(tester);

    // The name is the label, not only the tooltip: NVDA on Windows does not read a tooltip.
    const expected = {
      'Play': 'play',
      'Back 10 seconds': 'seek 0:55',
      'Forward 10 seconds': 'seek 1:15',
      'Volume down': 'volume 75',
      'Volume up': 'volume 85',
      'Mute': 'mute',
    };
    for (final MapEntry(key: name, value: call) in expected.entries) {
      final button = find.byTooltip(name);
      final data = tester.getSemantics(button).getSemanticsData();
      expect(data.label, name);
      expect(data.flagsCollection.isButton, isTrue, reason: name);
      await tester.tap(button);
      expect(calls.list.last, call, reason: name);
    }
    await tester.tap(find.text('Subtitles and audio'));
    expect(calls.list.last, 'tracks');
    await tester.tap(find.text('Leave playback'));
    expect(calls.list.last, 'back');
    semantics.dispose();
  });

  testWidgets('Play/Pause has the focus at start, with the focus ring', (
    tester,
  ) async {
    await show(tester, Calls().overlay());

    expect(hasFocus(tester, find.byTooltip('Play')), isTrue);
    final play = tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip('Play'),
        matching: find.byType(IconButton),
      ),
    );
    // ui-spec 6.1: white in the player, at the width of the ring of the theme.
    final side = play.style!.side!.resolve({WidgetState.focused})!;
    final theme = ThemeCatalog.shipped.defaultTheme;
    expect(side.width, theme.focus.width);
    expect(side.color, theme.color(ColorRole.playerText));
  });

  testWidgets(
    'Tab follows the reading order: leave, seek bar, then the controls',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await show(tester, Calls().overlay());

      final order = [
        find.byTooltip('Forward 10 seconds'),
        find.byTooltip('Mute'),
        find.byTooltip('Volume down'),
        find.byTooltip('Volume up'),
        find.text('Subtitles and audio'),
        find.text('Leave playback'),
        seekBar(),
        find.byTooltip('Back 10 seconds'),
        find.byTooltip('Play'),
      ];
      for (final next in order) {
        await press(tester, LogicalKeyboardKey.tab);
        expect(hasFocus(tester, next), isTrue, reason: '$next');
      }
      semantics.dispose();
    },
  );

  testWidgets(
    'Left and Right on the seek bar move by 10 seconds, within the video',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final calls = Calls();
      await show(tester, calls.overlay(position: const Duration(seconds: 4)));
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(hasFocus(tester, seekBar()), isTrue);

      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(calls.list, ['seek 0:14', 'seek 0:00']); // not below zero

      await show(
        tester,
        calls.overlay(position: const Duration(minutes: 89, seconds: 55)),
      );
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(calls.list.last, 'seek 1:30:00'); // not past the end
      semantics.dispose();
    },
  );

  testWidgets('the volume, media and Menu keys work from any control', (
    tester,
  ) async {
    final calls = Calls();
    await show(tester, calls.overlay());

    // Matched by character, so they work on an AZERTY keyboard too.
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd, character: '+');
    await tester.sendKeyEvent(LogicalKeyboardKey.minus, character: '-');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM, character: 'm');
    await press(tester, LogicalKeyboardKey.mediaPlayPause);
    await press(tester, LogicalKeyboardKey.contextMenu);

    expect(calls.list, ['volume 85', 'volume 75', 'mute', 'play', 'tracks']);
  });

  testWidgets('the volume stays between 0 and 100', (tester) async {
    final calls = Calls();
    await show(tester, calls.overlay(volume: 98));
    await tester.tap(find.byTooltip('Volume up'));
    await show(tester, calls.overlay(volume: 3));
    await tester.tap(find.byTooltip('Volume down'));

    expect(calls.list, ['volume 100', 'volume 0']);
  });

  testWidgets('a seek, a volume change and play/pause are announced', (
    tester,
  ) async {
    final announced = listenToAnnouncements(tester);
    await show(tester, Calls().overlay());

    await tester.tap(find.byTooltip('Forward 10 seconds'));
    await tester.tap(find.byTooltip('Volume up'));
    await tester.tap(find.byTooltip('Mute'));
    await tester.tap(find.byTooltip('Play'));
    await show(tester, Calls().overlay(muted: true, playing: true));
    await tester.tap(find.byTooltip('Sound on'));
    await tester.tap(find.byTooltip('Pause'));

    expect(announced, [
      'Forward 10 seconds, 1:15',
      'Volume 85 %',
      'Muted',
      'Playing',
      'Sound on, volume 80 %',
      'Paused',
    ]);
  });

  testWidgets('the seek bar is a slider for the screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, Calls().overlay());

    final data = tester.getSemantics(seekBar()).getSemanticsData();
    expect(data.flagsCollection.isSlider, isTrue);
    expect(data.value, '1:05 of 1:30:00');
    expect(data.increasedValue, '1:15 of 1:30:00');
    expect(data.decreasedValue, '0:55 of 1:30:00');
    semantics.dispose();
  });

  testWidgets('a click on the seek bar goes to that point', (tester) async {
    final semantics = tester.ensureSemantics();
    final calls = Calls();
    await show(tester, calls.overlay());

    await tester.tap(seekBar()); // its middle
    expect(calls.list, ['seek 45:00']);
    semantics.dispose();
  });

  testWidgets('the seek bar does nothing while the duration is unknown', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final calls = Calls();
    await show(tester, calls.overlay(duration: Duration.zero));

    await tester.tap(seekBar());
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await tester.tap(find.byTooltip('Forward 10 seconds'));

    expect(calls.list, isEmpty);
    expect(
      tester.getSemantics(seekBar()),
      isSemantics(isSlider: true, hasEnabledState: true, isEnabled: false),
    );
    semantics.dispose();
  });

  test(
    'the volume of the app is clamped, and a change turns the sound back on',
    () {
      final volume = PlayerVolume();
      expect([volume.level, volume.muted], [100, false]);

      volume.toggleMute();
      expect(volume.muted, isTrue);
      volume.setLevel(140);
      expect([volume.level, volume.muted], [100, false]);
      volume.setLevel(-5);
      expect(volume.level, 0);
    },
  );

  group('subtitles', () {
    /// The overlay with [lines] of subtitles under it, as the player lays them out.
    Future<void> showSubtitles(
      WidgetTester tester, {
      required bool raised,
      List<String> lines = const ['Hello,', 'world'],
      SubtitleStyle style = const SubtitleStyle(),
    }) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                PlayerSubtitles(lines: lines, raised: raised, style: style),
                Calls().overlay(),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder box() => find.ancestor(
      of: find.text('Hello,\nworld'),
      matching: find.byType(DecoratedBox),
    );

    testWidgets('while the overlay is shown, they sit above the seek bar', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await showSubtitles(tester, raised: true);

      final subtitles = tester.getRect(box().first);
      final bar = tester.getRect(seekBar());
      expect(subtitles.bottom, lessThanOrEqualTo(bar.top));
      expect(subtitles.center.dx, 960); // centred
      expect(subtitles.width, lessThanOrEqualTo(800));
      semantics.dispose();
    });

    testWidgets(
      'hidden overlay: at the bottom margin, in the box of ui-spec 6.12',
      (tester) async {
        await showSubtitles(tester, raised: false);

        expect(tester.getRect(box().first).bottom, 1080 - 84);
        final decoration =
            tester.widget<DecoratedBox>(box().first).decoration
                as BoxDecoration;
        // `scrim` of the tokens, #000000C7: black at 78 %.
        expect(decoration.color, SubtitleBackground.translucent.color);
        expect(decoration.borderRadius, BorderRadius.circular(8));
      },
    );

    testWidgets('no line, no box; never read by the screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await showSubtitles(tester, raised: false, lines: const ['  ', '']);
      expect(
        find.descendant(
          of: find.byType(PlayerSubtitles),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );

      await showSubtitles(tester, raised: false);
      expect(find.bySemanticsLabel(RegExp('Hello')), findsNothing);
      semantics.dispose();
    });

    testWidgets(
      'drawn in the style of the profile, still above the seek bar at 200 %',
      (tester) async {
        await showSubtitles(
          tester,
          raised: true,
          style: const SubtitleStyle(
            size: 200,
            color: SubtitleColor.yellow,
            background: SubtitleBackground.opaque,
          ),
        );

        final text = tester.widget<Text>(find.text('Hello,\nworld'));
        expect(text.style?.fontSize, 80);
        expect(text.style?.color, SubtitleColor.yellow.color);
        final decoration =
            tester.widget<DecoratedBox>(box().first).decoration
                as BoxDecoration;
        expect(decoration.color, SubtitleBackground.opaque.color);
        final subtitles = tester.getRect(box().first);
        expect(subtitles.width, lessThanOrEqualTo(1600));
        expect(
          subtitles.bottom,
          lessThanOrEqualTo(tester.getRect(seekBar()).top),
        );
      },
    );
  });
}
