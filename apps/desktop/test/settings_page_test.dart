import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/main.dart';

import 'daemon_gate_test.dart' show contrast, recordAnnouncements;
import 'fake_client.dart'
    show
        FakeClient,
        backToMenu,
        libraryClient,
        openDevicesTab,
        pumpApp,
        windows;
import 'semantics_check.dart';

/// The focusable row (or tab) showing [text].
Finder row(String text) => find.widgetWithText(FocusableActionDetector, text);

/// Whether the focused node is the one of the widget found, or below it.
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

/// Starts the app, chooses the active profile, then opens Settings from the Home entry, with the
/// arrows and Enter only, on « Accessibility ».
Future<void> openSettingsScreen(
  WidgetTester tester, {
  FakeClient? client,
  DeviceSettings? settings,
  List<String>? spoken,
}) async {
  await pumpApp(
    tester,
    SalonApp(
      client: client ?? FakeClient(),
      settings: settings,
      speak: spoken == null ? null : (text) async => spoken.add(text),
    ),
  );
  await backToMenu(tester);
  for (var i = 0; i < ShellSection.settings.index; i++) {
    await press(tester, LogicalKeyboardKey.arrowDown);
  }
  await press(tester, LogicalKeyboardKey.enter);
}

/// Opens Settings, then its « Devices and remote » tab.
Future<void> openSettings(WidgetTester tester, FakeClient client) async {
  await openSettingsScreen(tester, client: client);
  await openDevicesTab(tester);
}

void main() {
  testWidgets(
    'lists the paired phones, each named « Revoke <name> » with its position, focus on Pair',
    (tester) async {
      await openSettings(tester, FakeClient());

      expect(find.text('DEVICES AND REMOTE'), findsOneWidget);
      expect(find.text('Pixel 8'), findsOneWidget);
      expect(find.text('Galaxy'), findsOneWidget);
      expect(find.bySemanticsLabel('Revoke Pixel 8, 1 of 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Revoke Galaxy, 2 of 2'), findsOneWidget);
      expect(focused(tester, row('Pair a phone')), isTrue);
    },
    variant: windows,
  );

  testWidgets('says when no phone is paired', (tester) async {
    await openSettings(tester, FakeClient()..paired = []);

    expect(find.text('No phone is paired.'), findsOneWidget);
  }, variant: windows);

  testWidgets(
    'a revocation needs a confirmation: Cancel is focused and keeps the phone',
    (tester) async {
      final client = FakeClient();
      await openSettings(tester, client);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, row('Pixel 8')), isTrue);

      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Revoke Pixel 8?'), findsOneWidget);
      expect(
        focused(tester, find.widgetWithText(TextButton, 'Cancel')),
        isTrue,
      );

      await press(tester, LogicalKeyboardKey.enter);
      expect(client.revoked, isEmpty);
      expect(find.text('Pixel 8'), findsOneWidget);
      expect(focused(tester, row('Pixel 8')), isTrue);
    },
    variant: windows,
  );

  testWidgets(
    'Revoke removes the phone, announces it and focuses the next row',
    (tester) async {
      final client = FakeClient();
      await openSettings(tester, client);
      // Recorded from here: the profile screen announces « Who is watching? » on the way in.
      final announced = recordAnnouncements(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);

      await press(tester, LogicalKeyboardKey.enter);
      await tester.tap(find.widgetWithText(FilledButton, 'Revoke'));
      await tester.pumpAndSettle();

      expect(client.revoked, ['d1']);
      expect(find.text('Pixel 8'), findsNothing);
      expect(find.text('Pixel 8 was revoked.'), findsOneWidget);
      expect(announced, ['Pixel 8 was revoked.']);
      expect(focused(tester, row('Galaxy')), isTrue);
    },
    variant: windows,
  );

  testWidgets(
    'when the reload after a revocation fails, the phone is gone and Retry has the focus',
    (tester) async {
      final client = FakeClient();
      await openSettings(tester, client);
      await press(tester, LogicalKeyboardKey.arrowDown);

      await press(tester, LogicalKeyboardKey.enter);
      client.devicesError = 'The daemon is restarting.';
      await tester.tap(find.widgetWithText(FilledButton, 'Revoke'));
      await tester.pumpAndSettle();

      expect(client.revoked, ['d1']);
      expect(find.text('Pixel 8'), findsNothing);
      expect(find.text('The daemon is restarting.'), findsOneWidget);
      expect(focused(tester, row('Retry')), isTrue);
    },
    variant: windows,
  );

  testWidgets('two phones with the same name are told apart by their id', (
    tester,
  ) async {
    final client = FakeClient()
      ..paired = [
        const PairedDevice('a1', 'Pixel 7'),
        const PairedDevice('b2', 'Pixel 7'),
      ];
    final semantics = tester.ensureSemantics();
    await openSettings(tester, client);

    expect(find.text('ID a1'), findsOneWidget);
    expect(find.text('ID b2'), findsOneWidget);
    final rows = tester.getSemantics(row('ID b2'));
    expect(rows.hint, 'ID b2');
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.textContaining('(ID a1)'), findsOneWidget);
    semantics.dispose();
  }, variant: windows);

  testWidgets(
    'a refused revocation is written and announced, the phone stays',
    (tester) async {
      final client = FakeClient()..revokeError = 'This device is not paired.';
      await openSettings(tester, client);
      // Recorded from here: the profile screen announces « Who is watching? » on the way in.
      final announced = recordAnnouncements(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);

      await press(tester, LogicalKeyboardKey.enter);
      await tester.tap(find.widgetWithText(FilledButton, 'Revoke'));
      await tester.pumpAndSettle();

      const message =
          'Pixel 8 could not be revoked: This device is not paired.';
      expect(find.text(message), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(announced, [message]);
      expect(find.text('Pixel 8'), findsOneWidget);
      expect(focused(tester, row('Pixel 8')), isTrue);
    },
    variant: windows,
  );

  testWidgets('a refused list is written, and Retry asks again', (
    tester,
  ) async {
    final client = FakeClient()
      ..devicesError = 'The daemon refused the local token.';
    await openSettings(tester, client);

    expect(find.text('The daemon refused the local token.'), findsOneWidget);
    expect(find.text('Pixel 8'), findsNothing);

    client.devicesError = null;
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(tester, row('Retry')), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Pixel 8'), findsOneWidget);
    expect(focused(tester, row('Pair a phone')), isTrue);
  }, variant: windows);

  testWidgets(
    'from Home with the arrows, Enter and Back: pair, revoke, back to the menu',
    (tester) async {
      final client = FakeClient();
      await openSettings(tester, client);

      // Pair a phone: the code shows; Back closes the dialog, on its row.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(find.text('1 2 3 4 5 1'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(focused(tester, row('Pair a phone')), isTrue);

      // Revoke the second phone: Right goes from Cancel to Revoke in the confirmation.
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, row('Galaxy')), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter);
      expect(client.revoked, ['d2']);
      expect(focused(tester, row('Pixel 8')), isTrue); // the row before it

      // Back: to the section list, then to the menu, then Home.
      await press(tester, LogicalKeyboardKey.escape);
      expect(focused(tester, row('Devices and remote')), isTrue);
      await press(tester, LogicalKeyboardKey.escape);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Menu: Settings');
      // Home opens with the focus in it, as Enter does: on its first element, the entry of the empty
      // Movies row (the library of this test is empty).
      await press(tester, LogicalKeyboardKey.escape);
      expect(focused(tester, row('Open Movies')), isTrue);
    },
    variant: windows,
  );

  testWidgets('Enter on the section goes into its panel, Left goes back', (
    tester,
  ) async {
    await openSettings(tester, FakeClient());

    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focused(tester, row('Devices and remote')), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    expect(focused(tester, row('Pair a phone')), isTrue);
  }, variant: windows);

  testWidgets(
    'the Sources tab opens its panel, selected in place of Devices and remote, and Left and Back return to it',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openSettings(tester, FakeClient());
      expect(
        tester.getSemantics(find.bySemanticsLabel('Devices and remote').first),
        isSemantics(isButton: true, isSelected: true, hasSelectedState: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Sources').first),
        isSemantics(isButton: true, isSelected: false, hasSelectedState: true),
      );

      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, row('Sources')), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(focused(tester, row('Manage the sources')), isTrue);
      expect(find.text('Pair a phone'), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Sources').first),
        isSemantics(
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          isFocusable: true,
        ),
      );

      // The open tab, not « Devices and remote », the one nearest to the row.
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused(tester, row('Sources')), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.escape);
      expect(focused(tester, row('Sources')), isTrue);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'Manage the sources opens the sources page, and the movies are read again when it closes',
    (tester) async {
      final client = libraryClient();
      await pumpApp(tester, SalonApp(client: client));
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
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter); // the Sources tab
      final before = client.gridPages.length;
      expect(before, 1);

      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Add a source'), findsOneWidget); // on the sources page
      await press(tester, LogicalKeyboardKey.escape);

      expect(focused(tester, row('Manage the sources')), isTrue);
      expect(client.gridPages.length, greaterThan(before));
      // First pages only: the grids start again.
      expect(client.gridPages.skip(before), everyElement((0, 50)));
    },
    variant: windows,
  );

  testWidgets(
    'a screen reader can read every element of the panels, the confirmation and the pairing dialog',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = FakeClient()..revokeError = 'This device is not paired.';
      await openSettingsScreen(tester, client: client);
      expectReadableFocus(tester); // Accessibility
      await openDevicesTab(tester);
      expectReadableFocus(tester);

      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter); // the confirmation
      expectReadableFocus(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter); // refused: the error
      expectReadableFocus(tester);

      await press(tester, LogicalKeyboardKey.arrowUp);
      // The pairing dialog: its countdown never lets the frames settle.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expectReadableFocus(tester);
      await press(tester, LogicalKeyboardKey.escape);

      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter); // the Sources panel
      expectReadableFocus(tester);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('a screen reader can read the error of the list and its Retry', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openSettings(
      tester,
      FakeClient()..devicesError = 'The daemon refused the local token.',
    );
    expectReadableFocus(tester);
    semantics.dispose();
  }, variant: windows);

  testWidgets(
    'Accessibility opens first: the Speech switch, off, says its state, and Enter turns it on and off',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final settings = DeviceSettings();
      await openSettingsScreen(tester, settings: settings);
      final announced = recordAnnouncements(tester);

      expect(find.text('READING AND VISION'), findsOneWidget);
      expect(focused(tester, row('Speech')), isTrue);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Speech')),
        isSemantics(
          label: 'Speech',
          hint: 'Reads aloud the element that gets the focus. Not with a screen reader (NVDA, Orca): both would speak.',
          hasToggledState: true,
          isToggled: false,
          isButton: false,
          isFocused: true,
        ),
      );
      expect(find.text('Off'), findsOneWidget); // written, not only drawn
      expectReadableFocus(tester);

      await press(tester, LogicalKeyboardKey.enter);
      expect(settings.speech, isTrue);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Speech')),
        isSemantics(hasToggledState: true, isToggled: true),
      );
      expect(find.text('On'), findsOneWidget);
      expect(announced, ['Setting applied.']);

      await press(tester, LogicalKeyboardKey.enter);
      expect(settings.speech, isFalse);
      expect(find.text('Off'), findsOneWidget);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'turned on, the speech reads the switch at once, and turned off it is silent',
    (tester) async {
      final spoken = <String>[];
      await openSettingsScreen(tester, spoken: spoken);
      expect(spoken, isEmpty); // off by default

      await press(tester, LogicalKeyboardKey.enter);
      expect(spoken, [
        'Setting applied. Settings. Speech, switch, on, Reads aloud the element that gets the focus. '
            'Not with a screen reader (NVDA, Orca): both would speak.',
      ]);

      await press(tester, LogicalKeyboardKey.enter); // off
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(spoken, hasLength(1));
    },
    variant: windows,
  );

  testWidgets(
    'a setting that cannot be saved is written and announced, and still applies',
    (tester) async {
      // A file where the folder of the settings should be: it cannot be created.
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('dvl_settings'),
      );
      addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));
      final blocker = File('${dir!.path}${Platform.pathSeparator}dvl');
      await tester.runAsync(() => blocker.writeAsString(''));
      final settings = DeviceSettings(
        file: File('${blocker.path}${Platform.pathSeparator}device.json'),
      );
      await openSettingsScreen(tester, settings: settings);
      final announced = recordAnnouncements(tester);

      await tester.runAsync(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(settings.speech, isTrue);
      expect(find.textContaining('could not be saved'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(announced.single, startsWith('The setting could not be saved'));
    },
    variant: windows,
  );

  testWidgets('the text of the screen has a contrast of 4.5:1 at least', (
    tester,
  ) async {
    await openSettings(tester, FakeClient());
    final colors = Theme.of(tester.element(row('Pair a phone'))).colorScheme;

    for (final (text, fill) in [
      (colors.onSurface, colors.surfaceContainer), // row names
      (colors.onSurfaceVariant, colors.surfaceContainer), // descriptions
      (colors.onSurface, colors.surfaceContainerHighest), // the open section
      (colors.primary, colors.surface), // section titles
      (colors.onSurface, colors.surface), // status lines, the other sections
    ]) {
      expect(contrast(text, fill), greaterThanOrEqualTo(4.5));
    }
  });
}
