import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/focus_navigation.dart';
import 'package:salon_desktop/focus_style.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/player_page.dart';

import 'home_page_test.dart'
    show FakeClient, FakeLink, openMovies, scan, useTvScreen, windows;

/// The library tile showing [title] (the details pane may show the same text).
Finder tile(String title) => find.widgetWithText(InkWell, title);

Finder button(String label) => find.widgetWithText(OutlinedButton, label);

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

Future<FakeLink> openLibrary(WidgetTester tester) async {
  final link = FakeLink();
  useTvScreen(tester);
  await tester.pumpWidget(
    SalonApp(
      client: FakeClient(
        known: [const Source('s1', 'http://nas/m')],
        result: scan(),
      ),
      link: link,
      playerBuilder: (command) => TextButton(
        autofocus: true,
        onPressed: () {},
        child: Text('playing ${command.title}'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await openMovies(tester);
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
  testWidgets('the arrows go from the list to the buttons and back', (
    tester,
  ) async {
    await openLibrary(tester);
    expect(focused(tester, tile('Big Buck Bunny (2008)')), isTrue);

    // The buttons are above the list, on the right: Up goes to the nearest one.
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(tester, button('Sources')), isTrue);
    await press(
      tester,
      LogicalKeyboardKey.arrowRight,
    ); // nothing on the right: the focus stays
    expect(focused(tester, button('Sources')), isTrue);

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(tester, tile('Big Buck Bunny (2008)')), isTrue);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(tester, tile('Demo Show, season 01 episode 02')), isTrue);
  }, variant: windows);

  testWidgets('Tab follows the reading order: menu, buttons, then the list', (
    tester,
  ) async {
    await openLibrary(tester);

    final order = <bool Function()>[
      () => focused(tester, tile('Spring')),
      () => focused(tester, tile('Demo Show, season 01 episode 02')),
      // At the end of the library Tab goes on to the menu, so it is no trap.
      for (final section in ShellSection.values)
        () =>
            FocusManager.instance.primaryFocus?.debugLabel ==
            'Menu: ${section.label}',
      () => focused(tester, button('Sources')),
      () => focused(tester, tile('Big Buck Bunny (2008)')),
    ];
    for (final isNext in order) {
      await press(tester, LogicalKeyboardKey.tab);
      expect(isNext(), isTrue);
    }
  }, variant: windows);

  testWidgets('Back closes a dialog and gives the focus back to its row', (
    tester,
  ) async {
    useTvScreen(tester);
    await tester.pumpWidget(SalonApp(client: FakeClient()));
    await tester.pumpAndSettle();
    for (var i = 0; i < ShellSection.settings.index; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    await press(tester, LogicalKeyboardKey.enter);
    final pairRow = find.widgetWithText(
      FocusableActionDetector,
      'Pair a phone',
    );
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
    'Back leaves the player for the library, on the item that had the focus',
    (tester) async {
      final link = await openLibrary(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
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
    await openLibrary(tester);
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
      [4, FocusableCard.focusedScale],
    );
    expect(
      tester.getRect(tile('Spring')).width, // what is drawn, after the scale
      greaterThan(tester.getRect(tile('Big Buck Bunny (2008)')).width),
    );
  }, variant: windows);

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
