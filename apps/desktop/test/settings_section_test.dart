import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/main.dart';

import 'fake_client.dart';

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Starts the app and opens Settings, the last entry of the menu.
Future<void> openSettings(WidgetTester tester, FakeClient client) async {
  useTvScreen(tester);
  await tester.pumpWidget(SalonApp(client: client));
  await tester.pumpAndSettle();
  await backToMenu(tester);
  for (var i = 0; i < ShellSection.settings.index; i++) {
    await press(tester, LogicalKeyboardKey.arrowDown);
  }
  await press(tester, LogicalKeyboardKey.enter);
}

bool hasFocus(WidgetTester tester, String label) =>
    Focus.of(tester.element(find.text(label))).hasFocus;

void main() {
  testWidgets(
    'Settings lists Sources, Paired phones and Pair a phone, focused from the first, each a button',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openSettings(tester, libraryClient());

      expect(hasFocus(tester, 'Sources'), isTrue);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(hasFocus(tester, 'Paired phones'), isTrue);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(hasFocus(tester, 'Pair a phone'), isTrue);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(hasFocus(tester, 'Pair a phone'), isTrue); // the last row
      expect(
        tester.getSemantics(find.text('Pair a phone')),
        isSemantics(
          label: 'Pair a phone',
          isButton: true,
          isFocusable: true,
          isFocused: true,
        ),
      );
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('Pair a phone opens the pairing dialog with the code', (
    tester,
  ) async {
    await openSettings(tester, libraryClient());

    await tester.tap(find.text('Pair a phone'));
    await tester.pump();
    await tester.pump();

    expect(find.text('1 2 3 4 5 1'), findsOneWidget);
  }, variant: windows);

  testWidgets('Paired phones opens the list of paired phones', (tester) async {
    await openSettings(tester, libraryClient());

    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);

    expect(find.text('Pixel 8'), findsOneWidget);
  }, variant: windows);

  testWidgets(
    'Sources opens the sources page, and the movies are read again when it closes',
    (tester) async {
      final client = libraryClient();
      useTvScreen(tester);
      await tester.pumpWidget(SalonApp(client: client));
      await tester.pumpAndSettle();
      await backToMenu(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(
        tester,
        LogicalKeyboardKey.enter,
      ); // Movies, built from now on
      await press(tester, LogicalKeyboardKey.escape); // back to its menu entry
      for (
        var i = ShellSection.movies.index;
        i < ShellSection.settings.index;
        i++
      ) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      await press(tester, LogicalKeyboardKey.enter); // Settings
      final before = client.gridPages.length;
      expect(before, 1);

      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Add a source'), findsOneWidget); // on the sources page
      await press(tester, LogicalKeyboardKey.escape);

      expect(hasFocus(tester, 'Sources'), isTrue);
      expect(client.gridPages.length, greaterThan(before));
      expect(
        client.gridPages.skip(before),
        everyElement((0, 50)),
      ); // first pages only: the grids start again
    },
    variant: windows,
  );
}
