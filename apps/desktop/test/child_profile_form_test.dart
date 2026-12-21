import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/main.dart' show SalonApp;
import 'package:salon_desktop/setting_row.dart';

import 'daemon_gate_test.dart' show recordAnnouncements;
import 'fake_client.dart' show FakeClient, backToMenu, pumpApp, windows;
import 'focus_navigation_test.dart' show focused, press;
import 'home_section_test.dart' show homeClient;
import 'profile_code_test.dart' show focusedBox, typeCode;
import 'profile_form_test.dart'
    show nameField, openCreation, openEdition, tapButton;
import 'profile_menu_test.dart' show openProfileMenu;
import 'profiles_page_test.dart' show card, openProfiles;
import 'semantics_check.dart';

/// A household with a child, Léa (up to 12, code 2580). Camille, an adult, is active.
FakeClient family() => FakeClient()
  ..household = const [
    Profile(1, 'Camille'),
    Profile(2, 'Sam'),
    Profile(3, 'Léa', isChild: true, maxAgeRating: 12),
  ]
  ..codes[3] = '2580';

/// The focusable row named [name].
Finder row(String name) => find.widgetWithText(SettingRow, name);

/// Moves down until the row [name] has the focus.
Future<void> goDownTo(WidgetTester tester, String name) async {
  for (var i = 0; i < 6 && !focused(tester, row(name)); i++) {
    await press(tester, LogicalKeyboardKey.arrowDown);
  }
  expect(focused(tester, row(name)), isTrue);
}

void main() {
  testWidgets(
    'create a child profile with the arrows and OK: the switch, the rating and the code typed twice',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = recordAnnouncements(tester);
      final client = FakeClient();
      await openCreation(tester, client);
      await tester.enterText(nameField, 'Léa');

      expect(row('Maximum rating'), findsNothing); // off by default
      await goDownTo(tester, 'Child profile');
      expect(
        tester.getSemantics(find.bySemanticsLabel('Child profile')),
        isSemantics(
          hasToggledState: true,
          isToggled: false,
          isFocused: true,
          hint:
              'A child does not see the movies and series above the maximum rating, '
              'nor those without a rating.',
        ),
      );
      await press(tester, LogicalKeyboardKey.enter);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Child profile')),
        isSemantics(hasToggledState: true, isToggled: true, isFocused: true),
      );

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, row('Maximum rating')), isTrue);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Maximum rating')),
        isSemantics(
          isSlider: true,
          value: 'All ages',
          increasedValue: '10 years',
        ),
      );
      announced.clear();
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(announced, ['10 years', '12 years']);
      expectReadableFocus(tester);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedBox(), isNotNull);
      while (focusedBox() != 1) {
        await press(tester, LogicalKeyboardKey.arrowLeft);
      }
      await typeCode(tester, '2580');
      await press(tester, LogicalKeyboardKey.enter);
      expect(focusedBox(label: 'Code again'), 1);
      expectReadableFocus(tester);
      await typeCode(tester, '2580');
      await press(tester, LogicalKeyboardKey.enter);
      expect(
        focused(tester, find.widgetWithText(FilledButton, 'Save')),
        isTrue,
      );
      await press(tester, LogicalKeyboardKey.enter);

      expect(client.created, [('Léa', null)]);
      expect(client.savedAs, [(true, 12, '2580')]);
      // On the list: an icon and a word, and the name read by the screen reader.
      expect(focused(tester, card('Léa')), isTrue);
      expect(
        find.descendant(of: card('Léa'), matching: find.text('Child')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: card('Léa'),
          matching: find.byIcon(Icons.child_care),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Léa, child profile, 3 of 3'),
        findsOneWidget,
      );
      semantics.dispose();
    },
  );

  testWidgets(
    'Left on the first digit goes back up to the rating, and to the first code',
    (tester) async {
      await openEdition(tester, family(), 'Léa');
      await goDownTo(tester, 'Maximum rating');
      await press(tester, LogicalKeyboardKey.arrowDown);
      while (focusedBox(label: 'New code') != 1) {
        await press(tester, LogicalKeyboardKey.arrowLeft);
      }
      // Nothing typed: the present code is kept, Enter goes on.
      await press(tester, LogicalKeyboardKey.enter);
      expect(focusedBox(label: 'New code again'), 1);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedBox(label: 'New code'), 1);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused(tester, row('Maximum rating')), isTrue);
    },
  );

  testWidgets(
    'two codes that differ are refused before asking the daemon, and typed again',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = recordAnnouncements(tester);
      final client = FakeClient();
      await openCreation(tester, client);
      await tester.enterText(nameField, 'Léa');
      await goDownTo(tester, 'Child profile');
      await press(tester, LogicalKeyboardKey.enter);

      await tapButton(tester, 'Save');
      const missing = 'Type a code of 4 digits twice.';
      expect(find.text(missing), findsOneWidget);
      expect(announced.last, missing);
      expect(focusedBox(), 1);

      await typeCode(tester, '2580');
      await press(tester, LogicalKeyboardKey.enter);
      await typeCode(tester, '2581');
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.enter);
      const different = 'The two codes are not the same. Type them again.';
      expect(find.text(different), findsOneWidget);
      expect(announced.last, different);
      expect(focusedBox(), 1);
      for (final label in ['Code', 'Code again']) {
        for (var place = 1; place <= 4; place++) {
          final digit = find.bySemanticsLabel('$label, digit $place of 4');
          expect(tester.getSemantics(digit).value, 'empty');
        }
      }
      expectReadableFocus(tester);
      expect(client.created, isEmpty);
      semantics.dispose();
    },
  );

  testWidgets(
    'changing a child profile asks its code; without a new code the present one is kept',
    (tester) async {
      final client = family();
      await openEdition(tester, client, 'Léa');
      await tester.enterText(nameField, 'Léa-Rose');
      await goDownTo(tester, 'Maximum rating');
      await press(tester, LogicalKeyboardKey.arrowLeft); // 10
      await tapButton(tester, 'Save');

      expect(
        find.text('Type the code of Léa to change this profile.'),
        findsOneWidget,
      );
      await typeCode(tester, '1111');
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Wrong code'), findsOneWidget);
      expect(client.changed, isEmpty);
      await typeCode(tester, '2580');
      await press(tester, LogicalKeyboardKey.enter);

      expect(client.changed, [(3, 'Léa-Rose', null)]);
      expect(client.savedAs, [(true, 10, null)]);
      expect(find.text('Manage profiles'), findsOneWidget);
      expect(focused(tester, card('Léa-Rose')), isTrue);
    },
  );

  testWidgets('Back from the code keeps the form and what was typed in it', (
    tester,
  ) async {
    final client = family();
    await openEdition(tester, client, 'Léa');
    await tester.enterText(nameField, 'Léa-Rose');
    await tapButton(tester, 'Save');
    await press(tester, LogicalKeyboardKey.escape);

    expect(find.text('Edit the profile'), findsOneWidget);
    expect(find.text('Léa-Rose'), findsOneWidget);
    expect(client.changed, isEmpty);
  });

  testWidgets('a child profile gets a new code, or becomes an adult one', (
    tester,
  ) async {
    final client = family();
    await openEdition(tester, client, 'Léa');
    await goDownTo(tester, 'Maximum rating');
    await press(tester, LogicalKeyboardKey.arrowDown);
    while (focusedBox(label: 'New code') != 1) {
      await press(tester, LogicalKeyboardKey.arrowLeft);
    }
    for (var i = 0; i < 2; i++) {
      await typeCode(tester, '1379');
      await press(tester, LogicalKeyboardKey.enter);
    }
    await press(tester, LogicalKeyboardKey.enter); // Save
    await typeCode(tester, '2580');
    await press(tester, LogicalKeyboardKey.enter);
    expect(client.savedAs, [(true, 12, '1379')]);

    await press(tester, LogicalKeyboardKey.enter); // Léa again
    await goDownTo(tester, 'Child profile');
    await press(tester, LogicalKeyboardKey.enter); // off
    await tapButton(tester, 'Save');
    await typeCode(tester, '1379');
    await press(tester, LogicalKeyboardKey.enter);
    expect(client.savedAs.last, (false, null, null));
    expect(find.text('Child'), findsNothing);
  });

  testWidgets('deleting a child profile asks its code after the confirmation', (
    tester,
  ) async {
    final client = family();
    await openEdition(tester, client, 'Léa');
    await tapButton(tester, 'Delete the profile');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(
      find.text('Type the code of Léa to delete this profile.'),
      findsOneWidget,
    );
    expect(client.deleted, isEmpty);
    await typeCode(tester, '2580');
    await press(tester, LogicalKeyboardKey.enter);

    expect(client.deleted, [3]);
    expect(find.text('Léa'), findsNothing);
    expect(focused(tester, card('Camille')), isTrue);
  });

  testWidgets(
    'each refusal of the daemon is written next to what it is about, and focuses it',
    (tester) async {
      final announced = recordAnnouncements(tester);
      final client = FakeClient();
      await openEdition(tester, client, 'Sam');

      Future<void> refused(String reason, String? code) async {
        client
          ..saveError = reason
          ..saveErrorCode = code;
        await tapButton(tester, 'Save');
        expect(find.text(reason), findsOneWidget);
        expect(announced.last, reason);
      }

      const taken = 'another profile already has this name';
      await refused(taken, 'name_taken');
      expect(focused(tester, nameField), isTrue);

      const last = 'the last adult profile cannot become a child profile';
      await refused(last, 'last_adult_profile');
      expect(find.text(taken), findsNothing); // the last refusal only
      expect(focused(tester, row('Child profile')), isTrue);
      expect(
        tester.getTopLeft(find.text(last)).dy,
        greaterThan(tester.getBottomLeft(row('Child profile')).dy),
      );

      const gone = 'Cannot reach the daemon at http://test.';
      await refused(gone, null);
      expect(find.text(last), findsNothing);
      expect(client.changed, isEmpty);
    },
  );

  testWidgets(
    'the active profile made a child stops the manage mode: it must be left first',
    (tester) async {
      final client = FakeClient();
      await openEdition(tester, client, 'Camille');
      await goDownTo(tester, 'Child profile');
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      while (focusedBox() != 1) {
        await press(tester, LogicalKeyboardKey.arrowLeft);
      }
      for (var i = 0; i < 2; i++) {
        await typeCode(tester, '2580');
        await press(tester, LogicalKeyboardKey.enter);
      }
      await press(tester, LogicalKeyboardKey.enter); // Save

      expect(client.savedAs, [(true, 0, '2580')]);
      expect(find.text('Who is watching?'), findsOneWidget);
      expect(
        find.textContaining('Leave the child profile Camille first'),
        findsOneWidget,
      );
      expect(focused(tester, card('Camille')), isTrue);
    },
  );

  testWidgets('the profile menu tells an adult from a child', (tester) async {
    for (final (rating, role) in [
      (12, 'Child, up to 12'),
      (0, 'Child, all ages'),
    ]) {
      final client = homeClient()
        ..household = [
          const Profile(1, 'Camille'),
          Profile(3, 'Léa', isChild: true, maxAgeRating: rating),
        ]
        ..activeId = 3;
      await pumpApp(tester, SalonApp(key: UniqueKey(), client: client));
      await openProfileMenu(tester);
      expect(find.text(role), findsOneWidget);
      expect(find.bySemanticsLabel('Léa, $role, profile menu'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
    }
  }, variant: windows);

  testWidgets(
    'the Series grid read for an adult is read again for the child profile',
    (tester) async {
      final client = homeClient()
        ..household = const [
          Profile(1, 'Camille'),
          Profile(3, 'Léa', isChild: true, maxAgeRating: 10),
        ];
      await pumpApp(tester, SalonApp(client: client));
      await backToMenu(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown); // Series
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.bySemanticsLabel('Demo Show, 2019, 1 of 1'), findsOneWidget);

      client.seriesItems = []; // what the daemon answers to the child
      await press(tester, LogicalKeyboardKey.escape);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp); // the profile chip
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.enter); // Switch profile
      await press(tester, LogicalKeyboardKey.arrowRight); // Léa
      await press(tester, LogicalKeyboardKey.enter);
      expect(client.activated, [1, 3]);

      expect(
        find.text('Demo Show', skipOffstage: false),
        findsNothing,
        reason: 'the section stays built behind Home',
      );
    },
    variant: windows,
  );

  testWidgets('nothing is cut at 150 % text size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final client = family();
    await openProfiles(tester, client);
    await openEdition(tester, client, 'Léa');
    await goDownTo(tester, 'Maximum rating');
    await press(tester, LogicalKeyboardKey.arrowDown);
    await typeCode(tester, '1');
    await tapButton(tester, 'Save');
    expect(find.text('Type a code of 4 digits twice.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
