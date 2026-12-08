import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/main.dart' show SalonApp;
import 'package:salon_desktop/focus_navigation.dart';
import 'package:salon_desktop/profiles_page.dart';
import 'package:salon_desktop/theme.dart';

import 'daemon_gate_test.dart' show recordAnnouncements;
import 'focus_navigation_test.dart' show focused, press;
import 'fake_client.dart' show FakeClient;
import 'semantics_check.dart';

/// The 1920 × 1080 canvas of the spec, so that the cards fit on one row as on a TV.
void useTvScreen(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(1920, 1080)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// « Who is watching? » with the keys of the app; the home screen is a text naming its profile.
Future<void> openProfiles(
  WidgetTester tester,
  FakeClient client, {
  VoidCallback? onQuit,
}) async {
  useTvScreen(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeCatalog.shipped.defaultTheme.data,
      builder: (context, child) => FocusNavigation(child: child!),
      home: ProfileGate(
        client: client,
        home: (profile, _) => Text('Home of ${profile.name}'),
        onQuit: onQuit ?? () {},
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The card or avatar choice that shows [text].
Finder card(String text) => find.widgetWithText(InkWell, text);

/// The width of the outline of a card: 4 when it has the focus, 1 otherwise.
double outline(WidgetTester tester, String text) {
  final box = tester.widget<Container>(
    find.descendant(of: card(text), matching: find.byType(Container)).first,
  );
  return (box.decoration! as BoxDecoration).border!.top.width;
}

void main() {
  testWidgets(
    'lists the profiles and Add a profile, says its title, and focuses the profile used last',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = recordAnnouncements(tester);
      await openProfiles(tester, FakeClient()..activeId = 2);

      expect(announced, ['Who is watching?']);
      expect(
        tester.getSemantics(find.text('Who is watching?')),
        isSemantics(isHeader: true),
      );
      expect(find.text('Camille'), findsOneWidget);
      expect(find.text('Add a profile'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Sam, profile, 2 of 2')),
        isSemantics(isButton: true, isFocusable: true, isFocused: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Camille, profile, 1 of 2')),
        isSemantics(isButton: true, isFocusable: true, isFocused: false),
      );
      expect(find.bySemanticsLabel('Add a profile'), findsOneWidget);
      expectReadableFocus(tester);
      semantics.dispose();
    },
  );

  testWidgets('an avatar is fetched from the daemon with the token', (
    tester,
  ) async {
    await openProfiles(tester, FakeClient());

    final image = tester.widget<SvgPicture>(find.byType(SvgPicture));
    final loader = image.bytesLoader as SvgNetworkLoader;
    expect(loader.url, 'http://192.168.1.10:8000/avatars/fox');
    expect(loader.headers, {'Authorization': 'Bearer t0k'});
    // Camille has no avatar: her initial is drawn.
    expect(
      find.descendant(of: card('Camille'), matching: find.text('C')),
      findsOneWidget,
    );
  });

  testWidgets(
    'on a fresh install no profile is active: the focus is on the first one',
    (tester) async {
      await openProfiles(tester, FakeClient()..activeId = null);

      expect(focused(tester, card('Camille')), isTrue);
    },
  );

  testWidgets(
    'the arrows move between the cards with a visible focus, and Enter opens the home screen of that profile',
    (tester) async {
      final client = FakeClient();
      final ring = ThemeCatalog.shipped.defaultTheme.focus.width;
      await openProfiles(tester, client);
      expect(focused(tester, card('Camille')), isTrue);
      expect(outline(tester, 'Camille'), ring);

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(tester, card('Sam')), isTrue);
      expect([outline(tester, 'Camille'), outline(tester, 'Sam')], [1, ring]);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(tester, card('Add a profile')), isTrue);
      expect(outline(tester, 'Add a profile'), ring);
      await press(tester, LogicalKeyboardKey.arrowDown);
      final manage = find.widgetWithText(OutlinedButton, 'Manage profiles');
      expect(focused(tester, manage), isTrue);
      // The theme gives every Material button the width of the ring.
      expect(
        Theme.of(tester.element(manage)).outlinedButtonTheme.style!.side!
            .resolve({WidgetState.focused})!
            .width,
        ring,
      );

      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused(tester, card('Camille')), isTrue);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter);

      expect(client.activated, [2]);
      expect(find.text('Home of Sam'), findsOneWidget);
    },
  );

  testWidgets('Back asks before quitting, with the focus on Cancel', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var quits = 0;
    await openProfiles(tester, FakeClient(), onQuit: () => quits++);

    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Quit DVL?'), findsOneWidget);
    expect(focused(tester, find.widgetWithText(TextButton, 'Cancel')), isTrue);
    expectReadableFocus(tester);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Quit DVL?'), findsNothing);
    expect(quits, 0);
    expect(focused(tester, card('Camille')), isTrue);

    await press(tester, LogicalKeyboardKey.escape);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect(quits, 1);
    semantics.dispose();
  });

  testWidgets(
    'a refused choice is written out and announced, and the page stays',
    (tester) async {
      final announced = recordAnnouncements(tester);
      final client = FakeClient()
        ..activateError = 'Cannot reach the daemon at http://test.';
      await openProfiles(tester, client);

      await press(tester, LogicalKeyboardKey.enter);

      expect(
        find.text('Cannot reach the daemon at http://test.'),
        findsOneWidget,
      );
      expect(announced.last, 'Cannot reach the daemon at http://test.');
      expect(find.text('Home of Camille'), findsNothing);
      expect(focused(tester, card('Camille')), isTrue);
    },
  );

  testWidgets('when the profiles cannot be read, Retry asks again', (
    tester,
  ) async {
    final client = FakeClient()
      ..profilesError = 'Cannot reach the daemon at http://test.';
    await openProfiles(tester, client);

    expect(
      find.textContaining('The profiles could not be read.'),
      findsOneWidget,
    );
    expect(focused(tester, find.widgetWithText(FilledButton, 'Retry')), isTrue);

    client.profilesError = null;
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Who is watching?'), findsOneWidget);
    expect(focused(tester, card('Camille')), isTrue);
  });

  testWidgets(
    'the built-in speech synthesis reads the card that gets the focus',
    (tester) async {
      final spoken = <String>[];
      useTvScreen(tester);
      await tester.pumpWidget(
        SalonApp(
          client: FakeClient(),
          speak: (text) async => spoken.add(text),
          settings: DeviceSettings(speech: true),
        ),
      );
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowRight);

      // The title the screen announces, read once, with the first card.
      expect(spoken, [
        'Who is watching? Camille, profile, 1 of 2, button',
        'Sam, profile, 2 of 2, button',
        'Add a profile, button',
      ]);
    },
  );
}
