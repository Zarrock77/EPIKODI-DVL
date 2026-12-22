import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/main.dart' show SalonApp;
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/profile_code.dart';

import 'daemon_gate_test.dart' show recordAnnouncements;
import 'fake_client.dart' show FakeClient, FakeLink, pumpApp, windows;
import 'focus_navigation_test.dart' show focused, press;
import 'home_section_test.dart'
    show countOf, focusedLabel, focusedOn, homeClient, springResume;
import 'profile_menu_test.dart' show openProfileMenu;
import 'profiles_page_test.dart' show card, openProfiles, useTvScreen;
import 'semantics_check.dart';

/// A household where the child profile Léa is active: its code is 2580.
T withChild<T extends FakeClient>(T client) => client
  ..household = const [
    Profile(1, 'Camille'),
    Profile(2, 'Sam'),
    Profile(3, 'Léa', isChild: true),
  ]
  ..activeId = 3
  ..codes[3] = '2580';

const digitKeys = [
  LogicalKeyboardKey.digit0,
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];

/// Types [code] with the number keys, in the code field that has the focus.
Future<void> typeCode(WidgetTester tester, String code) async {
  for (final digit in code.split('')) {
    await press(tester, digitKeys[int.parse(digit)]);
  }
}

/// The box of the digit [place], from 1.
Finder box(int place, {String label = 'Code'}) =>
    find.bySemanticsLabel('$label, digit $place of 4');

/// The box that has the focus, from 1; null when it is elsewhere.
int? focusedBox({String label = 'Code'}) {
  final name = FocusManager.instance.primaryFocus?.debugLabel ?? '';
  final prefix = '$label: digit ';
  return name.startsWith(prefix)
      ? int.parse(name.substring(prefix.length))
      : null;
}

/// From « Who is watching? » with the focus on Léa, the last card: Enter on Sam, the one before.
Future<void> chooseSam(WidgetTester tester) async {
  expect(focused(tester, card('Léa')), isTrue);
  await press(tester, LogicalKeyboardKey.arrowLeft);
  await press(tester, LogicalKeyboardKey.enter);
}

const leaveLea = 'Type the code of Léa to leave this child profile.';

void main() {
  testWidgets(
    'leaving a child profile asks its code, and the right one opens the other profile',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = recordAnnouncements(tester);
      final client = withChild(FakeClient());
      await openProfiles(tester, client);

      await chooseSam(tester);
      expect(find.text('Profile code'), findsOneWidget);
      expect(find.text(leaveLea), findsOneWidget);
      expect(announced, ['Who is watching?', 'Profile code', leaveLea]);
      expect(focusedBox(), 1);
      expect(client.activated, isEmpty);

      await typeCode(tester, '2580');
      expect(focusedBox(), 4);
      await press(tester, LogicalKeyboardKey.enter);

      expect(client.activated, [2]);
      expect(find.text('Home of Sam'), findsOneWidget);
      expect(find.text('Profile code'), findsNothing);
      semantics.dispose();
    },
  );

  testWidgets('each box has a name, a value and a readable focus', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openProfiles(tester, withChild(FakeClient()));
    await chooseSam(tester);

    for (var place = 1; place <= codeLength; place++) {
      expect(focusedBox(), place);
      expect(
        tester.getSemantics(box(place)),
        isSemantics(
          value: 'empty',
          isSlider: true,
          isFocusable: true,
          isFocused: true,
          hasIncreaseAction: true,
          hasDecreaseAction: true,
        ),
      );
      expectReadableFocus(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    // Out of the field, then back to it.
    expect(focusedOn(tester, 'Cancel'), isTrue);
    expectReadableFocus(tester);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedBox(), isNotNull);
    semantics.dispose();
  });

  testWidgets(
    'a typed digit is hidden and never announced, a digit chosen with the arrows is read out',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = recordAnnouncements(tester);
      await openProfiles(tester, withChild(FakeClient()));
      await chooseSam(tester);
      announced.clear();

      await typeCode(tester, '7');
      expect(focusedBox(), 2);
      expect(find.text('7'), findsNothing);
      expect(tester.getSemantics(box(1)).value, 'hidden digit');
      expect(announced, isEmpty);

      await press(tester, LogicalKeyboardKey.arrowDown); // from empty: 9
      expect(find.text('9'), findsOneWidget);
      expect(tester.getSemantics(box(2)).value, '9');
      await press(tester, LogicalKeyboardKey.arrowUp); // after 9: 0
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(find.text('1'), findsOneWidget);
      expect(announced, ['9', '0', '1']);

      // Hidden as soon as the focus leaves the box.
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('1'), findsNothing);
      expect(tester.getSemantics(box(2)).value, 'hidden digit');

      // The last digit does not move the focus: it is said to be taken, not which one it is.
      announced.clear();
      await typeCode(tester, '46');
      expect(announced, ['Digit 4 typed']);
      semantics.dispose();
    },
  );

  testWidgets('the built-in speech never says a typed digit', (tester) async {
    final spoken = <String>[];
    useTvScreen(tester);
    await tester.pumpWidget(
      SalonApp(
        client: withChild(FakeClient()),
        speak: (text) async => spoken.add(text),
        settings: DeviceSettings(speech: true),
      ),
    );
    await tester.pumpAndSettle();
    await chooseSam(tester);
    expect(
      spoken.last,
      'Profile code. $leaveLea Code, digit 1 of 4, empty, slider, Up and Down choose a digit',
    );
    spoken.clear();

    await typeCode(tester, '7');
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(spoken, [
      'Code, digit 2 of 4, empty, slider',
      '0',
      'Code, digit 1 of 4, hidden digit, slider, Up and Down choose a digit',
    ]);
  }, variant: windows);

  testWidgets(
    'a wrong code is written and announced, the boxes are emptied, and the child stays active',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = recordAnnouncements(tester);
      final client = withChild(FakeClient());
      await openProfiles(tester, client);
      await chooseSam(tester);

      await typeCode(tester, '1234');
      await press(tester, LogicalKeyboardKey.enter);

      expect(client.wrongCodes, ['1234']);
      expect(find.text('Wrong code'), findsOneWidget);
      expect(announced.last, 'Wrong code. Type the code again.');
      expect(focusedBox(), 1);
      for (var place = 1; place <= codeLength; place++) {
        expect(tester.getSemantics(box(place)).value, 'empty');
      }
      expectReadableFocus(tester);
      expect([client.activated, client.activeId], [isEmpty, 3]);

      await typeCode(tester, '2580');
      await press(tester, LogicalKeyboardKey.enter);
      expect(client.activated, [2]);
      semantics.dispose();
    },
  );

  testWidgets('after too many attempts, the message gives the time to wait', (
    tester,
  ) async {
    final announced = recordAnnouncements(tester);
    final client = withChild(FakeClient())
      ..codeBlockedFor = const Duration(seconds: 241);
    await openProfiles(tester, client);
    await chooseSam(tester);

    await typeCode(tester, '2580');
    await press(tester, LogicalKeyboardKey.enter);

    expect(find.text('Too many wrong codes'), findsOneWidget);
    expect(find.text('Try again in 5 minutes.'), findsOneWidget);
    expect(announced.last, 'Too many wrong codes. Try again in 5 minutes.');
    expect(focusedBox(), 1);
    expect(client.activated, isEmpty);
  });

  test('the wait is in seconds under a minute, then in minutes rounded up', () {
    expect([1, 59, 60, 61, 300].map((s) => spokenWait(Duration(seconds: s))), [
      '1 second',
      '59 seconds',
      '1 minute',
      '2 minutes',
      '5 minutes',
    ]);
    expect(spokenWait(null), 'a few minutes');
  });

  testWidgets('an incomplete code is not sent: the focus goes to its gap', (
    tester,
  ) async {
    final announced = recordAnnouncements(tester);
    final client = withChild(FakeClient());
    await openProfiles(tester, client);
    await chooseSam(tester);

    await typeCode(tester, '25');
    await press(tester, LogicalKeyboardKey.arrowRight); // the 4th box
    await press(tester, LogicalKeyboardKey.enter);

    expect(focusedBox(), 3);
    expect(announced.last, 'The code has 4 digits.');
    expect(client.wrongCodes, isEmpty);
  });

  testWidgets('Backspace erases the digits one by one, then goes back', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openProfiles(tester, withChild(FakeClient()));
    await chooseSam(tester);
    await typeCode(tester, '25');

    await press(tester, LogicalKeyboardKey.backspace); // box 3 is empty
    expect(focusedBox(), 2);
    expect(tester.getSemantics(box(2)).value, 'empty');
    await press(tester, LogicalKeyboardKey.backspace);
    expect(focusedBox(), 1);
    expect(find.text('Profile code'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.backspace);
    expect(find.text('Profile code'), findsNothing);
    expect(find.text('Who is watching?'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Back and Cancel return to the list, the child stays active', (
    tester,
  ) async {
    final client = withChild(FakeClient());
    await openProfiles(tester, client);
    await chooseSam(tester);
    await typeCode(tester, '25');
    await press(tester, LogicalKeyboardKey.escape);

    expect(find.text('Who is watching?'), findsOneWidget);
    expect(focused(tester, card('Sam')), isTrue);
    expect([client.activated, client.activeId], [isEmpty, 3]);

    await press(tester, LogicalKeyboardKey.enter);
    expect(focusedBox(), 1);
    for (var i = 0; i < codeLength; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    await press(tester, LogicalKeyboardKey.enter); // Cancel
    expect(find.text('Who is watching?'), findsOneWidget);
    expect(client.activeId, 3);
  });

  testWidgets(
    'the press that chose the profile, still held, does nothing in the code screen',
    (tester) async {
      final announced = recordAnnouncements(tester);
      await openProfiles(tester, withChild(FakeClient()));
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);

      expect(focusedBox(), 1);
      expect(announced.last, leaveLea);
    },
  );

  testWidgets(
    'the child profile itself opens without a code, and an adult one too when no child is active',
    (tester) async {
      final client = withChild(FakeClient());
      await openProfiles(tester, client);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Home of Léa'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      client.activeId = 1;
      await openProfiles(tester, client);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Home of Sam'), findsOneWidget);
    },
  );

  testWidgets(
    'adding and managing the profiles wait until the child profile is left',
    (tester) async {
      const reason =
          'Leave the child profile Léa first: choose another profile and type the code.';
      final announced = recordAnnouncements(tester);
      await openProfiles(tester, withChild(FakeClient()));

      await press(tester, LogicalKeyboardKey.arrowRight); // Add a profile
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text(reason), findsOneWidget);
      expect(announced.last, reason);
      expect(find.text('Name'), findsNothing);
      expect(focused(tester, card('Add a profile')), isTrue);

      announced.clear();
      await press(tester, LogicalKeyboardKey.arrowDown); // Manage profiles
      await press(tester, LogicalKeyboardKey.enter);
      expect(announced, [reason]);
      expect(find.text('Who is watching?'), findsOneWidget);
    },
  );

  testWidgets(
    'from the profile menu with the remote of the phone alone, Home shows the content of the new profile',
    (tester) async {
      final link = FakeLink();
      final client = withChild(homeClient());
      await pumpApp(tester, SalonApp(client: client, link: link));
      expect(countOf(tester, 'Continue watching'), '2 items');

      Future<void> remote(RemoteKey key, [int times = 1]) async {
        for (var i = 0; i < times; i++) {
          link.keyController.add(key);
          await tester.pumpAndSettle();
        }
      }

      // Manage profiles: refused, the page stays on the choice of a profile.
      await openProfileMenu(tester);
      await remote(RemoteKey.down);
      await remote(RemoteKey.ok);
      expect(find.text('Manage profiles'), findsOneWidget); // the button only
      expect(find.text('Who is watching?'), findsOneWidget);
      expect(
        find.textContaining('Leave the child profile Léa first'),
        findsOneWidget,
      );

      client.resumeEntries = [springResume];
      await remote(RemoteKey.left); // Sam
      await remote(RemoteKey.ok);
      expect(focusedBox(), 1);
      await remote(RemoteKey.up, 3); // 2
      await remote(RemoteKey.right);
      await remote(RemoteKey.down, 5); // 5
      await remote(RemoteKey.right);
      await remote(RemoteKey.down, 2); // 8
      await remote(RemoteKey.right);
      await remote(RemoteKey.up); // 0
      await remote(RemoteKey.ok);

      expect(client.activated, [3, 2]);
      expect(find.text('Who is watching?'), findsNothing);
      expect(find.text('Sam'), findsOneWidget); // in the header
      expect(countOf(tester, 'Continue watching'), '1 item');
      expect(focusedLabel(), 'Continue watching: poster 0');
    },
    variant: windows,
  );

  testWidgets('a refusal that is not about the code goes back to the list', (
    tester,
  ) async {
    final client = withChild(FakeClient());
    await openProfiles(tester, client);
    await chooseSam(tester);
    client.activateError = 'Cannot reach the daemon at http://test.';
    await typeCode(tester, '2580');
    await press(tester, LogicalKeyboardKey.enter);
    // Not reached: the code stays on screen to be sent again.
    expect(find.text('The code could not be checked'), findsOneWidget);
    expect(focusedBox(), 1);

    client
      ..activateError = 'no such profile'
      ..activateErrorCode = 'not_found';
    await typeCode(tester, '2580');
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Profile code'), findsNothing);
    expect(find.text('no such profile'), findsOneWidget);
  });

  testWidgets('nothing is cut at 150 % text size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openProfiles(tester, withChild(FakeClient()));
    await chooseSam(tester);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.enter); // incomplete
    await typeCode(tester, '1234');
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Wrong code'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
