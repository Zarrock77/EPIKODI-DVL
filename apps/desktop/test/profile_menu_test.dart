import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/theme.dart';

import 'fake_client.dart' show FakeClient, backToMenu, windows;
import 'semantics_check.dart';
import 'home_section_test.dart'
    show
        countOf,
        focusedLabel,
        focusedOn,
        homeClient,
        openHome,
        press,
        springResume;

/// From Home, goes up to the profile chip of the header and opens its menu.
Future<void> openProfileMenu(WidgetTester tester) async {
  await backToMenu(tester); // the Home entry, the first of the menu
  await press(tester, LogicalKeyboardKey.arrowUp);
  await press(tester, LogicalKeyboardKey.enter);
}

void main() {
  testWidgets(
    'Up from the first menu entry reaches the profile chip, a button that opens the profile menu',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openHome(tester, homeClient());
      await backToMenu(tester);

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedLabel(), 'Header: profile');
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('Camille, profile, opens a menu'),
        ),
        isSemantics(
          label: 'Camille, profile, opens a menu',
          isButton: true,
          isFocusable: true,
          isFocused: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );

      await press(tester, LogicalKeyboardKey.enter);
      expect(
        find.bySemanticsLabel('Camille, Adult, profile menu'),
        findsOneWidget,
      );
      expect(find.text('Adult'), findsOneWidget);
      expect(find.text('Manage profiles'), findsOneWidget);
      expect(focusedOn(tester, 'Switch profile'), isTrue);
      expectReadableFocus(tester);

      // Back closes the menu; the focus goes back to the chip, then down to the menu.
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('Switch profile'), findsNothing);
      expect(focusedLabel(), 'Header: profile');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedLabel(), 'Menu: Home');
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('Close closes the menu without changing anything', (
    tester,
  ) async {
    final client = homeClient();
    await openHome(tester, client);
    await openProfileMenu(tester);

    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedOn(tester, 'Close'), isTrue);
    await press(tester, LogicalKeyboardKey.enter);

    expect(find.text('Switch profile'), findsNothing);
    expect(find.text('Who is watching?'), findsNothing);
    expect(focusedLabel(), 'Header: profile');
    expect(client.activated, [1]); // only the choice at startup
  }, variant: windows);

  testWidgets(
    'a switch activates the other profile and reloads Home with its own rows',
    (tester) async {
      final client = homeClient();
      await openHome(tester, client);
      expect(countOf(tester, 'Continue watching'), '2 items');

      await openProfileMenu(tester);
      await press(tester, LogicalKeyboardKey.enter); // Switch profile
      expect(find.text('Who is watching?'), findsOneWidget);

      // What the daemon answers once Sam is active: Sam's resume points only.
      client.resumeEntries = [springResume];
      await press(tester, LogicalKeyboardKey.arrowRight); // Sam
      await press(tester, LogicalKeyboardKey.enter);

      expect(client.activated, [1, 2]);
      expect(find.text('Who is watching?'), findsNothing);
      expect(find.text('Sam'), findsOneWidget); // in the header
      expect(countOf(tester, 'Continue watching'), '1 item');
      expect(find.text('Demo Show · S1 E1 · Pilot'), findsNothing);
      // Home of the new profile, with the focus in it.
      expect(focusedLabel(), 'Continue watching: poster 0');
    },
    variant: windows,
  );

  testWidgets(
    'after a switch, the Movies grid shows the marks of the new profile',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = homeClient();
      await openHome(tester, client);
      await backToMenu(tester);
      await press(tester, LogicalKeyboardKey.arrowDown); // Movies
      await press(tester, LogicalKeyboardKey.enter);
      expect(
        find.bySemanticsLabel('Big Buck Bunny, 2008, 1 of 2'),
        findsOneWidget,
      );

      // What the daemon answers once Sam is active: Sam watched Big Buck Bunny.
      client.movieItems = [
        for (final movie in client.movieItems)
          CatalogueItem(
            id: movie.id,
            title: movie.title,
            year: movie.year,
            mediaId: movie.mediaId,
            streamUrl: movie.streamUrl,
            addedAt: movie.addedAt,
            progress: WatchProgress(watched: movie.id == 1),
          ),
      ];
      await press(tester, LogicalKeyboardKey.escape); // the Movies entry
      await press(tester, LogicalKeyboardKey.arrowUp); // Home
      await press(tester, LogicalKeyboardKey.arrowUp); // the profile chip
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.enter); // Switch profile
      await press(tester, LogicalKeyboardKey.arrowRight); // Sam
      await press(tester, LogicalKeyboardKey.enter);
      expect(client.activated, [1, 2]);

      await backToMenu(tester);
      await press(tester, LogicalKeyboardKey.arrowDown); // Movies
      await press(tester, LogicalKeyboardKey.enter);
      expect(
        find.bySemanticsLabel('Big Buck Bunny, 2008, watched, 1 of 2'),
        findsOneWidget,
      );
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'Back on « Who is watching? » goes back to the app, on the same profile, without asking to quit',
    (tester) async {
      final client = homeClient();
      await openHome(tester, client);
      await openProfileMenu(tester);
      await press(tester, LogicalKeyboardKey.enter); // Switch profile

      await press(tester, LogicalKeyboardKey.escape);

      expect(find.text('Who is watching?'), findsNothing);
      expect(find.text('Quit DVL?'), findsNothing);
      expect(find.text('Camille'), findsOneWidget);
      expect(
        countOf(tester, 'Continue watching'),
        '2 items',
      ); // still Camille's
      expect(focusedLabel(), 'Header: profile');
    },
    variant: windows,
  );

  testWidgets(
    'Manage profiles opens the manage mode; the header follows a rename, then the deletion of the active profile',
    (tester) async {
      final client = homeClient();
      await openHome(tester, client);
      await openProfileMenu(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter); // Manage profiles
      expect(find.text('Manage profiles'), findsOneWidget); // the title
      expect(find.text('Edit'), findsNWidgets(2));

      // What the profile form does, already tested with it: the daemon has the new name.
      await client.changeProfile(1, name: 'Cam');
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('Cam'), findsOneWidget);
      expect(
        countOf(tester, 'Continue watching'),
        '2 items',
      ); // still the same profile

      await press(
        tester,
        LogicalKeyboardKey.enter,
      ); // the chip still has the focus
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter);
      // Cam deleted: the daemon makes Sam, the oldest remaining profile, active.
      client.resumeEntries = [springResume];
      await client.deleteProfile(1);
      await press(tester, LogicalKeyboardKey.escape);

      expect(find.text('Sam'), findsOneWidget);
      expect(countOf(tester, 'Continue watching'), '1 item');
    },
    variant: windows,
  );

  testWidgets(
    'the built-in speech synthesis reads the chip and the options of the menu',
    (tester) async {
      final spoken = <String>[];
      await openHome(tester, FakeClient(), spoken: spoken);
      await backToMenu(tester);
      spoken.clear();

      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.arrowDown);

      // The menu is named on the way in.
      expect(spoken, [
        'Camille, profile, opens a menu, button',
        'Camille, Adult, profile menu. Switch profile, button',
        'Manage profiles, button',
      ]);
    },
    variant: windows,
  );

  testWidgets('a switch shows the theme saved for the other profile', (
    tester,
  ) async {
    final client = homeClient()..themes[2] = 'repere';
    await openHome(tester, client);
    Color background() =>
        Theme.of(tester.element(find.text('Home').last))
            .scaffoldBackgroundColor;
    expect(
      background(),
      ThemeCatalog.shipped.defaultTheme.color(ColorRole.background),
    );

    await openProfileMenu(tester);
    await press(tester, LogicalKeyboardKey.enter); // Switch profile
    await press(tester, LogicalKeyboardKey.arrowRight); // Sam
    await press(tester, LogicalKeyboardKey.enter);

    expect(client.activated, [1, 2]);
    expect(
      background(),
      ThemeCatalog.shipped['repere'].color(ColorRole.background),
    );
  }, variant: windows);
}
