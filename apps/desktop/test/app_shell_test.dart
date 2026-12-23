import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/daemon_client.dart' show Profile;
import 'package:salon_desktop/focus_style.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/subtitle_style.dart';
import 'package:salon_desktop/theme.dart';

import 'fake_client.dart'
    show
        FakeClient,
        SlowClient,
        backToMenu,
        libraryClient,
        pumpApp,
        useTvScreen,
        windows;
import 'semantics_check.dart';

/// The debug label of the focused node: `Menu: <section>` for a menu entry.
String? focusedLabel() => FocusManager.instance.primaryFocus?.debugLabel;

/// The menu entry of [label]: the widget under its semantics node, the one the screen reader reads.
Finder entry(String label) => find.descendant(
  of: find.widgetWithText(FocusableActionDetector, label),
  matching: find.byType(GestureDetector),
);

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Starts the app on the TV canvas, and goes from Home to its menu entry.
Future<void> openShell(
  WidgetTester tester, {
  List<String>? spoken,
  FakeClient? client,
  bool reduceAnimations = false,
}) async {
  // The active profile is chosen first: the shell opens after « Who is watching? ».
  await pumpApp(
    tester,
    SalonApp(
      client: client ?? libraryClient(),
      speak: spoken == null ? null : (text) async => spoken.add(text),
      settings: DeviceSettings(
        speech: spoken != null,
        reduceAnimations: reduceAnimations,
      ),
    ),
  );
  await backToMenu(tester);
}

/// Sends [key] and draws one frame, without waiting for a library that loads.
Future<void> pressOnce(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

/// From the Home entry, moves down to [section] and opens it.
Future<void> openSection(WidgetTester tester, ShellSection section) async {
  for (var i = 0; i < section.index; i++) {
    await press(tester, LogicalKeyboardKey.arrowDown);
  }
  await press(tester, LogicalKeyboardKey.enter);
}

/// Whether the poster or the row named [title] has the focus.
bool focusedTile(WidgetTester tester, String title) {
  final focus = FocusManager.instance.primaryFocus?.context;
  final tile = find.widgetWithText(FocusableActionDetector, title);
  if (focus == null || tile.evaluate().isEmpty) return false;
  final target = tester.element(tile);
  var inside = focus == target;
  focus.visitAncestorElements((element) {
    inside = inside || element == target;
    return !inside;
  });
  return inside;
}

void main() {
  testWidgets(
    'opens on Home: the focus is on its menu entry, then on its first poster once it is read',
    (tester) async {
      final client = SlowClient();
      await pumpApp(tester, SalonApp(client: client));

      for (final section in ShellSection.values) {
        expect(entry(section.label), findsOneWidget, reason: section.label);
      }
      expect(focusedLabel(), 'Menu: Home');

      client.answer();
      await tester.pumpAndSettle();
      expect(focusedLabel(), 'Recently added: poster 0');
    },
  );

  testWidgets('a Home with nothing to focus keeps the focus on its entry', (
    tester,
  ) async {
    await pumpApp(tester, SalonApp(client: FakeClient()));

    expect(find.text('Recently added'), findsOneWidget);
    expect(focusedLabel(), 'Menu: Home');
  });

  testWidgets(
    'Up and Down move in the menu and stop at its ends; above Home is the profile chip',
    (tester) async {
      await openShell(tester);

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedLabel(), 'Header: profile');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedLabel(), 'Header: profile');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedLabel(), 'Menu: Home');
      for (var i = 1; i < ShellSection.values.length; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(focusedLabel(), 'Menu: Settings');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedLabel(), 'Menu: Settings');
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedLabel(), 'Menu: Settings');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedLabel(), 'Menu: Search');
    },
  );

  testWidgets(
    'every section opens from Home with the arrows and Enter, and Back returns Home',
    (tester) async {
      await openShell(tester);

      for (final section in ShellSection.values.skip(1)) {
        await openSection(tester, section);
        final first = switch (section) {
          ShellSection.movies => 'Big Buck Bunny',
          ShellSection.series => 'Demo Show',
          _ => null,
        };
        if (first != null) {
          expect(focusedTile(tester, first), isTrue, reason: section.label);
          await press(tester, LogicalKeyboardKey.escape); // to the menu
        } else if (section == ShellSection.settings) {
          expect(focusedTile(tester, 'Speech'), isTrue);
          await press(tester, LogicalKeyboardKey.escape); // to the tab list
          await press(tester, LogicalKeyboardKey.escape); // to the menu
        } else if (section == ShellSection.extensions) {
          expect(find.text('No extension installed'), findsOneWidget);
          expect(focusedTile(tester, 'Install an extension'), isTrue);
          await press(tester, LogicalKeyboardKey.escape); // to the menu
        } else {
          // The title of the empty section, next to its menu entry.
          expect(find.text(section.label), findsNWidgets(2));
          expect(
            find.text(
              section == ShellSection.extensions
                  ? 'No extension installed'
                  : 'Not available yet',
            ),
            findsOneWidget,
          );
          // Nothing to focus in it: the focus stays on its entry.
          expect(focusedLabel(), 'Menu: ${section.label}');
        }
        // From the menu to Home, which takes the focus as Enter does, on its poster focused last.
        await press(tester, LogicalKeyboardKey.escape);
        expect(
          focusedLabel(),
          'Recently added: poster 0',
          reason: section.label,
        );
        await backToMenu(tester);
      }
    },
    variant: windows,
  );

  testWidgets(
    'Back goes from the content to the menu, Right and Left go between them',
    (tester) async {
      await openShell(tester);
      await openSection(tester, ShellSection.movies);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedTile(tester, 'Spring'), isTrue);

      await press(tester, LogicalKeyboardKey.escape);
      expect(focusedLabel(), 'Menu: Movies');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedTile(tester, 'Spring'), isTrue);

      // Big Buck Bunny is at the left edge of the grid: Left from it goes to the menu.
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedTile(tester, 'Big Buck Bunny'), isTrue);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedLabel(), 'Menu: Movies');
    },
    variant: windows,
  );

  testWidgets('a section keeps its focused element while another one is open', (
    tester,
  ) async {
    await openShell(tester);
    await openSection(tester, ShellSection.movies);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.escape);

    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expect(focusedTile(tester, 'Demo Show'), isTrue); // Series
    await press(tester, LogicalKeyboardKey.escape);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.enter);

    expect(focusedTile(tester, 'Spring'), isTrue);
  }, variant: windows);

  testWidgets(
    'a section that loads late does not take the focus once the user moved on in the menu',
    (tester) async {
      final client = SlowClient();
      await openShell(tester, client: client);

      // Movies opens while the daemon is slow: nothing to focus yet, the focus stays on its entry.
      await pressOnce(tester, LogicalKeyboardKey.arrowDown);
      await pressOnce(tester, LogicalKeyboardKey.enter);
      await tester.pump(); // the frame after the one that built the section
      expect(focusedLabel(), 'Menu: Movies');

      await pressOnce(tester, LogicalKeyboardKey.arrowDown);
      client.answer();
      await tester.pumpAndSettle();

      expect(
        find.text('Spring'),
        findsOneWidget,
      ); // the movies are shown, loaded
      expect(focusedLabel(), 'Menu: Series');

      // Right still goes into the open section, to its first element.
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedTile(tester, 'Big Buck Bunny'), isTrue);
    },
    variant: windows,
  );

  testWidgets(
    'a section that loads late takes the focus when the user stayed on its entry',
    (tester) async {
      final client = SlowClient();
      await openShell(tester, client: client);

      await pressOnce(tester, LogicalKeyboardKey.arrowDown);
      await pressOnce(tester, LogicalKeyboardKey.enter);
      await tester.pump();
      expect(focusedLabel(), 'Menu: Movies');

      client.answer();
      await tester.pumpAndSettle();

      expect(focusedTile(tester, 'Big Buck Bunny'), isTrue);
    },
    variant: windows,
  );

  testWidgets(
    'at 150 % text size the menu scrolls so that the focus ring stays in view',
    (tester) async {
      // The canvas keeps the menu 1080 high in any window: only wrapped labels make it scroll.
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(tester, SalonApp(client: libraryClient()));
      await backToMenu(tester); // from the first poster of Home

      final scrollable = find.ancestor(
        of: entry('Home'),
        matching: find.byType(Scrollable),
      );
      final menu = tester.getRect(scrollable);
      expect(
        tester.state<ScrollableState>(scrollable).position.maxScrollExtent,
        greaterThan(0),
      );
      void expectRingInView(ShellSection section) {
        final ring = tester
            .getRect(entry(section.label))
            .inflate(ThemeCatalog.shipped.defaultTheme.focus.extent);
        expect(
          ring.top >= menu.top && ring.bottom <= menu.bottom,
          isTrue,
          reason: '${section.label}: ring $ring, menu $menu',
        );
      }

      for (final section in ShellSection.values.skip(1)) {
        await press(tester, LogicalKeyboardKey.arrowDown);
        expectRingInView(section);
      }
      for (final section in ShellSection.values.reversed.skip(1)) {
        await press(tester, LogicalKeyboardKey.arrowUp);
        expectRingInView(section);
      }
    },
  );

  testWidgets('the logo of the menu is read once, as « DVL »', (tester) async {
    await openShell(tester);
    expect(find.bySemanticsLabel('DVL'), findsOneWidget);
  });

  testWidgets('Back on the Home menu entry does nothing', (tester) async {
    await openShell(tester);

    await press(tester, LogicalKeyboardKey.escape);
    expect(focusedLabel(), 'Menu: Home');
    expect(find.text('Recently added'), findsOneWidget);
  });

  testWidgets(
    'the screen reader gets a named menu of links with the open section selected',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openShell(tester);

      final menu = tester.getSemantics(find.bySemanticsLabel('Main menu'));
      expect(menu.getSemanticsData().role, SemanticsRole.navigation);
      expect(
        tester.getSemantics(entry('Home')),
        isSemantics(
          label: 'Home',
          isLink: true,
          isSelected: true,
          isFocusable: true,
          isFocused: true,
        ),
      );
      expect(
        tester.getSemantics(entry('Movies')),
        isSemantics(label: 'Movies', isLink: true, isSelected: false),
      );

      await openSection(tester, ShellSection.music);
      expect(
        tester.getSemantics(entry('Music')),
        isSemantics(isSelected: true, isFocused: true),
      );
      expect(
        tester.getSemantics(entry('Home')),
        isSemantics(isSelected: false),
      );
      semantics.dispose();
    },
  );

  testWidgets(
    'the focused entry has the ring, the open one a bold label besides its colour',
    (tester) async {
      await openShell(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);

      Finder ring(String label) => find.descendant(
        of: find.widgetWithText(FocusRing, label),
        matching: find.byType(Positioned),
      );
      FontWeight? weight(String label) => tester
          .widget<Text>(
            find.descendant(of: entry(label), matching: find.text(label)),
          )
          .style
          ?.fontWeight;

      expect(ring('Movies'), findsOneWidget);
      expect(ring('Home'), findsNothing);
      expect(weight('Home'), FontWeight.w700);
      expect(weight('Movies'), FontWeight.w400);
    },
  );

  testWidgets('a click on a menu entry opens its section', (tester) async {
    await openShell(tester);

    await tester.tap(entry('Music'));
    await tester.pumpAndSettle();

    expect(find.text('Music'), findsNWidgets(2));
    expect(focusedLabel(), 'Menu: Music');
  });

  testWidgets('the key hint bar shows the keys that work where the focus is', (
    tester,
  ) async {
    await openShell(tester);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Back'), findsNothing); // Back does nothing on Home
    expect(find.text('↑ ↓ →'), findsOneWidget); // Right goes into Home

    await openSection(tester, ShellSection.music);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
    expect(
      find.text('↑ ↓'),
      findsOneWidget,
    ); // Music is not built: nothing on the right

    await press(tester, LogicalKeyboardKey.escape); // Home, in its content
    await backToMenu(tester);
    await openSection(tester, ShellSection.movies);
    expect(find.text('← ↑ → ↓'), findsOneWidget);
    expect(find.text('Choose'), findsOneWidget);
    expect(find.text('Menu'), findsOneWidget);

    await press(
      tester,
      LogicalKeyboardKey.escape,
    ); // to the menu: Right goes back into Movies
    expect(find.text('↑ ↓ →'), findsOneWidget);
  }, variant: windows);

  testWidgets(
    'the built-in speech reads the menu entry that gets the focus, and if it is open',
    (tester) async {
      final spoken = <String>[];
      await openShell(tester, spoken: spoken);
      // The profile screen with its card, the first poster of Home once read (with the name of
      // the section, on the way in), then back to the menu.
      expect(spoken, [
        'Who is watching? Camille, profile, 1 of 2, button',
        'Home. Big Buck Bunny, 2008, movie, 1 of 3, button',
        'Home, link, selected',
      ]);

      spoken.clear();
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(spoken, ['Movies, link']);
    },
  );

  testWidgets(
    'a screen reader can read every focusable element of each section',
    (tester) async {
      final semantics = tester.ensureSemantics();
      for (final section in ShellSection.values) {
        await tester.pumpWidget(const SizedBox()); // a new app for each section
        await openShell(tester);
        await openSection(tester, section);
        expect(
          find.bySemanticsLabel(section.label),
          findsWidgets,
          reason: section.label,
        );
        expectReadableFocus(tester);
      }
      semantics.dispose();
    },
  );

  testWidgets('the clock shows the time on 24 hours and follows the minutes', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 24, 20, 45, 30);
    useTvScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          client: FakeClient(),
          profile: const Profile(1, 'Camille'),
          onProfileChanged: (_) {},
          themes: ThemeSelection(ThemeCatalog.shipped),
          subtitles: SubtitleStyleSelection(),
          now: () => now,
        ),
      ),
    );
    expect(find.text('20:45'), findsOneWidget);

    now = DateTime(2026, 11, 24, 20, 46);
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('20:46'), findsOneWidget);
  });

  testWidgets(
    'uses the subtitle style saved for the profile, and the other one after a switch',
    (tester) async {
      const large = SubtitleStyle(size: 150, color: SubtitleColor.yellow);
      final client = FakeClient()..subtitleStyles[2] = large;
      final subtitles = SubtitleStyleSelection();
      Widget shell(Profile profile) => MaterialApp(
        home: AppShell(
          client: client,
          profile: profile,
          onProfileChanged: (_) {},
          themes: ThemeSelection(ThemeCatalog.shipped),
          subtitles: subtitles,
        ),
      );
      useTvScreen(tester);
      await tester.pumpWidget(shell(const Profile(1, 'Camille')));
      await tester.pumpAndSettle();
      expect(subtitles.value, const SubtitleStyle());

      await tester.pumpWidget(shell(const Profile(2, 'Sam')));
      await tester.pumpAndSettle();
      expect(subtitles.value, large);
    },
  );

  testWidgets(
    'a subtitle style chosen while the saved one is read is not undone by the answer',
    (tester) async {
      final client = _SlowStyle();
      final subtitles = SubtitleStyleSelection();
      useTvScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(
            client: client,
            profile: const Profile(1, 'Camille'),
            onProfileChanged: (_) {},
            themes: ThemeSelection(ThemeCatalog.shipped),
            subtitles: subtitles,
          ),
        ),
      );
      const chosen = SubtitleStyle(size: 200);
      subtitles.select(chosen); // in Settings, before the daemon answers

      client.read.complete(const SubtitleStyle(size: 75));
      await tester.pumpAndSettle();
      expect(subtitles.value, chosen);
    },
  );
}

/// A daemon that answers the subtitle style of the profile when the test says so.
class _SlowStyle extends FakeClient {
  final read = Completer<SubtitleStyle>();

  @override
  Future<SubtitleStyle> subtitleStyle(int id) => read.future;
}
