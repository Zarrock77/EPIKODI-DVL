import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/detail_page.dart';
import 'package:salon_desktop/focus_navigation.dart';
import 'package:salon_desktop/focus_style.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/player_page.dart';
import 'package:salon_desktop/theme.dart';

import 'fake_client.dart'
    show FakeLink, backToMenu, libraryClient, openSettingsTab, pumpApp, windows;

/// The poster, or the settings row, named [title].
Finder tile(String title) =>
    find.widgetWithText(FocusableActionDetector, title);

/// Whether the focused node belongs to the widget found: its own node is built below it.
bool focused(WidgetTester tester, Finder finder) {
  final focus = FocusManager.instance.primaryFocus?.context;
  if (focus == null) return false;
  final target = tester.element(finder);
  var inside = focus == target;
  focus.visitAncestorElements((element) {
    inside = inside || element == target;
    return !inside;
  });
  return inside;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Starts the app and opens [section] (Movies by default) from the menu.
Future<FakeLink> openLibrary(
  WidgetTester tester, [
  ShellSection section = ShellSection.movies,
]) async {
  final link = FakeLink();
  await pumpApp(
    tester,
    SalonApp(
      client: libraryClient(),
      link: link,
      playerBuilder: (media, url, _) => TextButton(
        autofocus: true,
        onPressed: () {},
        child: Text('playing ${media.title}'),
      ),
    ),
  );
  await backToMenu(tester);
  for (var i = 0; i < section.index; i++) {
    await press(tester, LogicalKeyboardKey.arrowDown);
  }
  await press(tester, LogicalKeyboardKey.enter);
  return link;
}

/// A page pushed over a first one, with the shared keys, so that Back has somewhere to go.
Future<void> openPushed(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => FocusNavigation(child: child!),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => Scaffold(body: page))),
          child: const Text('First page'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('First page'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Tab follows the reading order: the posters, the profile chip, the menu, then the posters again',
    (tester) async {
      await openLibrary(tester);
      expect(focused(tester, tile('Big Buck Bunny')), isTrue);

      final order = <bool Function()>[
        () => focused(tester, tile('Spring')),
        // At the end of the grid Tab goes on to the profile chip and the menu (ui-spec 8), so it is
        // no trap.
        () =>
            FocusManager.instance.primaryFocus?.debugLabel == 'Header: profile',
        for (final section in ShellSection.values)
          () =>
              FocusManager.instance.primaryFocus?.debugLabel ==
              'Menu: ${section.label}',
        () => focused(tester, tile('Big Buck Bunny')),
      ];
      for (final isNext in order) {
        await press(tester, LogicalKeyboardKey.tab);
        expect(isNext(), isTrue);
      }
    },
    variant: windows,
  );

  group('a key held down', () {
    /// Holds [key] as Windows does: 30 repeats in a second.
    Future<void> hold(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      VoidCallback? onRepeat,
    }) async {
      await tester.sendKeyDownEvent(key);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 33));
        await tester.sendKeyRepeatEvent(key);
        onRepeat?.call();
      }
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Enter opens a dialog and stays in it: it does not close and open again, which flashes',
      (tester) async {
        await openLibrary(tester, ShellSection.settings);
        await openSettingsTab(tester, 'Devices and remote');
        await press(tester, LogicalKeyboardKey.arrowDown);

        // Cancel has the focus in the dialog: a repeat would press it.
        await hold(
          tester,
          LogicalKeyboardKey.enter,
          onRepeat: () => expect(find.text('Revoke Pixel 8?'), findsOneWidget),
        );
        expect(find.text('Revoke Pixel 8?'), findsOneWidget);
        await press(tester, LogicalKeyboardKey.enter); // a new press chooses
        expect(find.text('Revoke Pixel 8?'), findsNothing);
      },
      variant: windows,
    );

    testWidgets('Back goes back once', (tester) async {
      await openLibrary(tester);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(MoviePage), findsOneWidget);

      await hold(tester, LogicalKeyboardKey.escape);
      expect(find.byType(MoviePage), findsNothing);
      expect(focused(tester, tile('Big Buck Bunny')), isTrue); // not the menu
    }, variant: windows);

    testWidgets(
      'in a text field, Space and Backspace keep writing and deleting, Enter submits once',
      (tester) async {
        final text = TextEditingController(text: 'Camille');
        addTearDown(text.dispose);
        await openPushed(tester, TextField(controller: text, autofocus: true));

        /// Whether the app takes the repeat of [key]. Otherwise the system writes its character.
        Future<bool> takes(LogicalKeyboardKey key) async {
          await tester.sendKeyDownEvent(key);
          final taken = await tester.sendKeyRepeatEvent(key);
          await tester.sendKeyUpEvent(key);
          return taken;
        }

        expect(await takes(LogicalKeyboardKey.space), isFalse);
        expect(await takes(LogicalKeyboardKey.enter), isTrue);
        await hold(tester, LogicalKeyboardKey.backspace);
        expect(text.text, isEmpty);
        expect(find.byType(TextField), findsOneWidget); // still on the page
      },
      variant: windows,
    );
  });

  testWidgets('Back closes a dialog and gives the focus back to its row', (
    tester,
  ) async {
    await openLibrary(tester, ShellSection.settings);
    await openSettingsTab(tester, 'Devices and remote');
    final pairRow = tile('Pair a phone');
    expect(focused(tester, pairRow), isTrue);

    for (final back in [
      LogicalKeyboardKey.escape,
      LogicalKeyboardKey.browserBack,
      LogicalKeyboardKey.backspace,
    ]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(find.text('Enter this code in the phone app:'), findsOneWidget);
      expect(focused(tester, find.widgetWithText(TextButton, 'Close')), isTrue);

      await press(tester, back);
      expect(
        find.text('Enter this code in the phone app:'),
        findsNothing,
        reason: '$back',
      );
      expect(focused(tester, pairRow), isTrue);
    }
  }, variant: windows);

  testWidgets(
    'Back leaves the player for the library, on the poster that had the focus',
    (tester) async {
      final link = await openLibrary(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(tester, tile('Spring')), isTrue);

      link.controller.add(const PlayCommand(url: 'http://nas/a', title: 'A'));
      await tester.pumpAndSettle();
      expect(find.text('playing A'), findsOneWidget);

      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('playing A'), findsNothing);
      expect(focused(tester, tile('Spring')), isTrue);

      // From the library, Back goes to the menu, on the entry of its section.
      await press(tester, LogicalKeyboardKey.escape);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Menu: Movies');
    },
    variant: windows,
  );

  testWidgets(
    'in a text field Backspace deletes, and Up and Down leave the field',
    (tester) async {
      await openPushed(
        tester,
        const Column(
          children: [
            TextField(key: Key('first'), autofocus: true),
            TextField(key: Key('second')),
          ],
        ),
      );
      await tester.enterText(find.byKey(const Key('first')), 'abc');
      await tester.pumpAndSettle();

      await press(tester, LogicalKeyboardKey.backspace);
      expect(find.text('ab'), findsOneWidget);
      expect(find.text('First page'), findsNothing); // still on the pushed page

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, find.byKey(const Key('second'))), isTrue);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(tester, find.byKey(const Key('first'))), isTrue);

      // Escape still goes back from a text field.
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('First page'), findsOneWidget);
    },
  );

  testWidgets('Left and Right seek in the player, Up and Down leave the bar', (
    tester,
  ) async {
    final sought = <Duration>[];
    // The overlay is laid out on the TV canvas.
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await openPushed(
      tester,
      PlayerOverlay(
        title: 'Big Buck Bunny',
        playing: true,
        position: const Duration(minutes: 45),
        duration: const Duration(minutes: 90),
        volume: 100,
        muted: false,
        onPlayPause: () {},
        onSeek: sought.add,
        onVolume: (_) {},
        onMute: () {},
        onTracks: () {},
        onBack: () {},
      ),
    );
    final play = find.byTooltip('Pause');
    expect(focused(tester, play), isTrue);

    // The seek bar is above the controls.
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(tester, play), isFalse);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(sought, [const Duration(minutes: 45, seconds: 10)]);

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(tester, play), isTrue);
  });

  testWidgets('the focused card has a thick outline and is bigger', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => FocusNavigation(child: child!),
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final title in ['Big Buck Bunny', 'Spring'])
                FocusableCard(
                  label: title,
                  autofocus: title == 'Big Buck Bunny',
                  onPressed: () {},
                  child: Text(title),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder tile(String title) => find.widgetWithText(InkWell, title);
    double outline(String title) {
      final box = tester.widget<Container>(
        find.descendant(of: tile(title), matching: find.byType(Container)),
      );
      return (box.decoration! as BoxDecoration).border!.top.width;
    }

    double scale(String title) => tester
        .widget<AnimatedScale>(
          find.ancestor(of: tile(title), matching: find.byType(AnimatedScale)),
        )
        .scale;

    expect([outline('Spring'), scale('Spring')], [1, 1]);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(
      [outline('Spring'), scale('Spring')],
      [
        ThemeCatalog.shipped.defaultTheme.focus.width,
        ThemeCatalog.shipped.defaultTheme.focus.scale,
      ],
    );
    expect(
      tester.getRect(tile('Spring')).width, // what is drawn, after the scale
      greaterThan(tester.getRect(tile('Big Buck Bunny')).width),
    );
  });

  testWidgets('the card grows at once when the system turns animations off', (
    tester,
  ) async {
    Future<void> show({required bool disableAnimations}) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: MaterialApp(
          home: Scaffold(
            body: FocusableCard(
              label: 'Spring',
              autofocus: true,
              onPressed: () {},
              child: const Text('Spring'),
            ),
          ),
        ),
      ),
    );
    Duration duration() =>
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).duration;

    await show(disableAnimations: false);
    expect(duration(), greaterThan(Duration.zero));
    await show(disableAnimations: true);
    expect(duration(), Duration.zero);
  });
}
