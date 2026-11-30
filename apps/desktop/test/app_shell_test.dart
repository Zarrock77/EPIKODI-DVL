import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/focus_style.dart';
import 'package:salon_desktop/main.dart';

import 'home_page_test.dart'
    show FakeClient, pumpApp, scan, useTvScreen, windows;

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

FakeClient oneSource() =>
    FakeClient(known: [const Source('s1', 'http://nas/m')], result: scan());

/// A slow daemon: the list of sources comes only when the test calls [answer].
class SlowClient extends FakeClient {
  SlowClient()
    : super(known: [const Source('s1', 'http://nas/m')], result: scan());

  final _answered = Completer<void>();

  void answer() => _answered.complete();

  @override
  Future<List<Source>> sources() async {
    await _answered.future;
    return super.sources();
  }
}

Future<void> openShell(
  WidgetTester tester, {
  List<String>? spoken,
  FakeClient? client,
}) async {
  // The active profile is chosen first: the shell opens after « Who is watching? ».
  await pumpApp(
    tester,
    SalonApp(
      client: client ?? oneSource(),
      speak: spoken == null ? null : (text) async => spoken.add(text),
    ),
  );
}

/// Sends [key] and draws one frame. While the library loads, its progress indicator never settles.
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

bool focusedTile(WidgetTester tester, String title) {
  final focus = FocusManager.instance.primaryFocus?.context;
  final tile = find.widgetWithText(InkWell, title);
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
  testWidgets('opens on Home, with the focus on its menu entry', (
    tester,
  ) async {
    await openShell(tester);

    for (final section in ShellSection.values) {
      expect(entry(section.label), findsOneWidget, reason: section.label);
    }
    expect(focusedLabel(), 'Menu: Home');
    expect(find.text('Not available yet'), findsOneWidget);
  });

  testWidgets('Up and Down move in the menu and stop at its ends', (
    tester,
  ) async {
    await openShell(tester);

    await press(tester, LogicalKeyboardKey.arrowUp);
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
  });

  testWidgets(
    'every section opens from Home with the arrows and Enter, and Back returns Home',
    (tester) async {
      await openShell(tester);

      for (final section in ShellSection.values.skip(1)) {
        await openSection(tester, section);
        if (section == ShellSection.movies) {
          expect(focusedTile(tester, 'Big Buck Bunny (2008)'), isTrue);
          await press(tester, LogicalKeyboardKey.escape); // to the menu
        } else if (section == ShellSection.settings) {
          expect(find.text('Pair a phone'), findsOneWidget);
          await press(tester, LogicalKeyboardKey.escape); // to the tab list
          await press(tester, LogicalKeyboardKey.escape); // to the menu
        } else {
          // The title of the empty section, next to its menu entry.
          expect(find.text(section.label), findsNWidgets(2));
          expect(find.text('Not available yet'), findsOneWidget);
          // Nothing to focus in it: the focus stays on its entry.
          expect(focusedLabel(), 'Menu: ${section.label}');
        }
        await press(tester, LogicalKeyboardKey.escape); // from the menu to Home
        expect(focusedLabel(), 'Menu: Home', reason: section.label);
      }
    },
    variant: windows,
  );

  testWidgets(
    'Back goes from the content to the menu, Right and Left go between them',
    (tester) async {
      await openShell(tester);
      await openSection(tester, ShellSection.movies);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedTile(tester, 'Spring'), isTrue);

      await press(tester, LogicalKeyboardKey.escape);
      expect(focusedLabel(), 'Menu: Movies');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedTile(tester, 'Spring'), isTrue);

      // Spring is at the left edge of the library: Left goes to the menu.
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
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.escape);

    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Not available yet'), findsOneWidget); // Series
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
      ); // the library is shown, loaded
      expect(focusedLabel(), 'Menu: Series');

      // Right still goes into the open section, to its first element.
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(Focus.of(tester.element(find.text('Sources'))).hasFocus, isTrue);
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

      expect(focusedTile(tester, 'Big Buck Bunny (2008)'), isTrue);
    },
    variant: windows,
  );

  testWidgets(
    'in a short window the menu scrolls so that the focus ring stays in view',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SalonApp(client: oneSource()));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter); // the active profile
      await tester.pumpAndSettle();

      final menu = tester.getRect(
        find.ancestor(of: entry('Home'), matching: find.byType(Scrollable)),
      );
      void expectRingInView(ShellSection section) {
        final ring = tester
            .getRect(entry(section.label))
            .inflate(FocusRing.extent);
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

  testWidgets('Back on the Home menu entry does nothing', (tester) async {
    await openShell(tester);

    await press(tester, LogicalKeyboardKey.escape);
    expect(focusedLabel(), 'Menu: Home');
    expect(find.text('Not available yet'), findsOneWidget);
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
    expect(
      find.text('↑ ↓'),
      findsOneWidget,
    ); // Home is not built: nothing on the right

    await openSection(tester, ShellSection.music);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
    expect(find.text('↑ ↓ →'), findsNothing);

    await press(tester, LogicalKeyboardKey.escape);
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
      expect(spoken, ['Camille, profile', 'Home, selected']);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(spoken, ['Camille, profile', 'Home, selected', 'Movies']);
    },
  );

  testWidgets('the clock shows the time on 24 hours and follows the minutes', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 24, 20, 45, 30);
    useTvScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(client: FakeClient(), now: () => now),
      ),
    );
    expect(find.text('20:45'), findsOneWidget);

    now = DateTime(2026, 11, 24, 20, 46);
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('20:46'), findsOneWidget);
  });
}
