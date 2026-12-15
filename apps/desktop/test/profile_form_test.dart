import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';

import 'daemon_gate_test.dart' show recordAnnouncements;
import 'focus_navigation_test.dart' show focused, press;
import 'fake_client.dart' show FakeClient;
import 'semantics_check.dart';
import 'profiles_page_test.dart' show card, openProfiles;

/// From « Who is watching? », with the keys only: the third card is « Add a profile ».
Future<void> openCreation(WidgetTester tester, FakeClient client) async {
  await openProfiles(tester, client);
  await press(tester, LogicalKeyboardKey.arrowRight);
  await press(tester, LogicalKeyboardKey.arrowRight);
  await press(tester, LogicalKeyboardKey.enter);
}

/// From the manage mode, the form of the profile named [name].
Future<void> openEdition(
  WidgetTester tester,
  FakeClient client,
  String name,
) async {
  await openProfiles(tester, client);
  await tester.tap(find.text('Manage profiles'));
  await tester.pumpAndSettle();
  await tester.tap(card(name));
  await tester.pumpAndSettle();
}

Finder get nameField => find.byType(TextField);

/// Taps a button at the bottom of the form, which scrolls.
Future<void> tapButton(WidgetTester tester, String label) async {
  // The field just typed in scrolls itself into view first.
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

/// Whether the avatar choice [label] shows « Chosen ».
bool shows(WidgetTester tester, String label) => tester
    .widget<Visibility>(
      find.ancestor(
        of: find.descendant(of: card(label), matching: find.text('Chosen')),
        matching: find.byType(Visibility),
      ),
    )
    .visible;

SemanticsNode avatar(WidgetTester tester, String label) =>
    tester.getSemantics(find.bySemanticsLabel('$label, avatar'));

void main() {
  testWidgets(
    'create: a name, an avatar chosen with the arrows, and the new profile gets the focus',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = recordAnnouncements(tester);
      final client = FakeClient();
      await openCreation(tester, client);

      expect(announced.last, 'Add a profile');
      expect(focused(tester, nameField), isTrue);
      await tester.enterText(nameField, 'Lou');
      await tester.pumpAndSettle();
      // « No image » draws the initial of the name being typed.
      expect(
        find.descendant(of: card('No image'), matching: find.text('L')),
        findsOneWidget,
      );

      // Down reaches the avatar nearest to the middle of the field; Left stops at the first one.
      await press(tester, LogicalKeyboardKey.arrowDown);
      for (var i = 0; i < 3; i++) {
        await press(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(focused(tester, card('No image')), isTrue);
      expect(
        avatar(tester, 'No image'),
        isSemantics(isButton: true, isFocused: true, isSelected: true),
      );
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(tester, card('Fox')), isTrue);
      await press(tester, LogicalKeyboardKey.enter);

      expect(avatar(tester, 'Fox'), isSemantics(isSelected: true));
      expect(avatar(tester, 'No image'), isSemantics(isSelected: false));
      // The choice is written, not only drawn: « Chosen » shows under Fox only.
      expect(
        [
          for (final label in ['No image', 'DVL logo', 'Fox', 'Owl'])
            shows(tester, label),
        ],
        [false, false, true, false],
      );
      expect(find.text('Animal avatars: Twemoji, CC BY 4.0'), findsOneWidget);
      expectReadableFocus(tester);

      await tapButton(tester, 'Save');

      expect(client.created, [('Lou', 'fox')]);
      expect(find.text('Who is watching?'), findsOneWidget);
      expect(focused(tester, card('Lou')), isTrue);
      semantics.dispose();
    },
  );

  testWidgets(
    'a name refused by the daemon is written under the field and announced, and the form stays',
    (tester) async {
      final announced = recordAnnouncements(tester);
      final client = FakeClient()
        ..saveError = 'another profile already has this name'
        ..saveErrorCode = 'name_taken';
      await openCreation(tester, client);

      await tester.enterText(nameField, 'Sam');
      await tapButton(tester, 'Save');

      expect(
        find.text('another profile already has this name'),
        findsOneWidget,
      );
      expect(announced.last, 'another profile already has this name');
      expect(focused(tester, nameField), isTrue);
      expect(
        find.text('Add a profile'),
        findsOneWidget,
      ); // the title of the form
      expect(client.created, isEmpty);
    },
  );

  testWidgets('an empty name is refused before asking the daemon', (
    tester,
  ) async {
    final client = FakeClient();
    await openCreation(tester, client);

    await tester.enterText(nameField, '   ');
    await tapButton(tester, 'Save');

    expect(find.text('Type a name for the profile.'), findsOneWidget);
    expect(client.created, isEmpty);
  });

  testWidgets(
    'Cancel leaves the form with nothing saved, the focus back on Add a profile',
    (tester) async {
      final client = FakeClient();
      await openCreation(tester, client);

      await tester.enterText(nameField, 'Lou');
      await press(tester, LogicalKeyboardKey.escape);

      expect(client.created, isEmpty);
      expect(find.text('Lou'), findsNothing);
      expect(focused(tester, card('Add a profile')), isTrue);
    },
  );

  testWidgets(
    'manage: a card opens its form, and the new name and avatar are saved',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = recordAnnouncements(tester);
      final client = FakeClient();
      await openProfiles(tester, client);
      await tester.tap(find.text('Manage profiles'));
      await tester.pumpAndSettle();

      expect(announced.last, 'Manage profiles');
      expect(find.text('Manage profiles'), findsOneWidget); // the title
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Edit'), findsNWidgets(2));
      expect(
        find.bySemanticsLabel('Sam, edit the profile, 2 of 2'),
        findsOneWidget,
      );
      expectReadableFocus(tester);

      await tester.tap(card('Sam'));
      await tester.pumpAndSettle();
      expect(find.text('Edit the profile'), findsOneWidget);
      expect(tester.widget<TextField>(nameField).controller!.text, 'Sam');
      expect(avatar(tester, 'Fox'), isSemantics(isSelected: true));

      await tester.enterText(nameField, 'Samuel');
      await tester.tap(card('No image'));
      await tester.pumpAndSettle();
      await tapButton(tester, 'Save');

      expect(client.changed, [(2, 'Samuel', null)]);
      expect(find.text('Samuel'), findsOneWidget);
      expect(focused(tester, card('Samuel')), isTrue);
      expect(find.text('Manage profiles'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Samuel, edit the profile, 2 of 2'),
        findsOneWidget,
      );

      await press(tester, LogicalKeyboardKey.escape); // leaves the manage mode
      expect(find.text('Who is watching?'), findsOneWidget);
      expect(find.text('Edit'), findsNothing);
      expect(focused(tester, card('Samuel')), isTrue);
      semantics.dispose();
    },
  );

  testWidgets(
    'a refused change keeps the form, with the reason under the name',
    (tester) async {
      final client = FakeClient()
        ..saveError = 'another profile already has this name'
        ..saveErrorCode = 'name_taken';
      await openEdition(tester, client, 'Sam');

      await tester.enterText(nameField, 'Camille');
      await tapButton(tester, 'Save');

      expect(
        find.text('another profile already has this name'),
        findsOneWidget,
      );
      expect(find.text('Edit the profile'), findsOneWidget);
      expect(client.changed, isEmpty);
    },
  );

  testWidgets(
    'delete: a confirmation with the focus on Cancel, then the profile goes and the first card gets the focus',
    (tester) async {
      final client = FakeClient();
      await openEdition(tester, client, 'Sam');

      // From the keys, so that the button has the focus to get back.
      Focus.of(tester.element(find.text('Delete the profile'))).requestFocus();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Delete Sam?'), findsOneWidget);
      expect(find.textContaining('history'), findsOneWidget);
      expect(find.textContaining('playback progress'), findsOneWidget);
      expect(
        focused(tester, find.widgetWithText(TextButton, 'Cancel')),
        isTrue,
      );
      await press(tester, LogicalKeyboardKey.enter);
      expect(client.deleted, isEmpty);
      expect(find.text('Edit the profile'), findsOneWidget);
      expect(
        focused(
          tester,
          find.widgetWithText(OutlinedButton, 'Delete the profile'),
        ),
        isTrue,
      );

      await press(tester, LogicalKeyboardKey.enter);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(client.deleted, [2]);
      expect(find.text('Sam'), findsNothing);
      expect(focused(tester, card('Camille')), isTrue);
    },
  );

  testWidgets(
    'the last profile cannot be deleted: the reason is written out and announced',
    (tester) async {
      final announced = recordAnnouncements(tester);
      final client = FakeClient()
        ..household = [const Profile(1, 'Camille')]
        ..deleteError = 'the last profile cannot be deleted';
      await openEdition(tester, client, 'Camille');

      await tapButton(tester, 'Delete the profile');
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('the last profile cannot be deleted'), findsOneWidget);
      expect(announced.last, 'the last profile cannot be deleted');
      expect(find.text('Edit the profile'), findsOneWidget);
      expect(client.deleted, isEmpty);
    },
  );

  testWidgets(
    'without the avatar list, the profile can still use its initial',
    (tester) async {
      final client = FakeClient()
        ..avatarsError = 'Cannot reach the daemon at http://test.';
      await openCreation(tester, client);

      expect(
        find.textContaining('The images could not be loaded'),
        findsOneWidget,
      );
      expect(find.text('No image'), findsOneWidget);
      expect(find.text('Animal avatars: Twemoji, CC BY 4.0'), findsNothing);

      await tester.enterText(nameField, 'Lou');
      await tapButton(tester, 'Save');
      expect(client.created, [('Lou', null)]);
    },
  );
}
