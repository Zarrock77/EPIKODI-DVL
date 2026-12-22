import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/profiles_page.dart';
import 'package:salon_desktop/settings_page.dart';
import 'package:salon_desktop/speech.dart';
import 'package:salon_desktop/subtitle_style.dart';
import 'package:salon_desktop/theme.dart';

import 'daemon_gate_test.dart' show recordAnnouncements;
import 'fake_client.dart'
    show
        FakeClient,
        backToMenu,
        libraryClient,
        openSettingsTab,
        pumpApp,
        windows;
import 'semantics_check.dart';

/// The focusable row (or tab) showing [text].
Finder row(String text) => find.widgetWithText(FocusableActionDetector, text);

/// [text] written in the row named [name].
Finder inRow(String name, String text) =>
    find.descendant(of: row(name), matching: find.text(text));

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

/// The status line holding [text], under the rows of the panel that has the focus, scrolled into view:
/// with the square letters of the test font, the rows push it below the panel's view.
Future<Finder> statusLine(WidgetTester tester, String text) async {
  final line = find.textContaining(text);
  final panel = Scrollable.of(FocusManager.instance.primaryFocus!.context!);
  await tester.scrollUntilVisible(
    line,
    100,
    scrollable: find.byWidget(panel.widget),
  );
  await tester.pumpAndSettle();
  return line;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Starts the app, chooses the active profile, then opens Settings from the Home entry, with the
/// arrows and Enter only, on « Accessibility ». [speak] replaces the fake voice that fills [spoken];
/// [voices] are the voices of the system.
Future<void> openSettingsScreen(
  WidgetTester tester, {
  FakeClient? client,
  DeviceSettings? settings,
  List<String>? spoken,
  Speak? speak,
  Future<List<SpeechVoice>> Function()? voices,
}) async {
  await pumpApp(
    tester,
    SalonApp(
      client: client ?? FakeClient(),
      settings: settings,
      speak:
          speak ?? (spoken == null ? null : (text) async => spoken.add(text)),
      voices: voices,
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
  await openSettingsTab(tester, 'Devices and remote');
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
      await openSettingsTab(tester, 'Sources');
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
      await openSettingsTab(tester, 'Devices and remote');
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

      // The daemon refuses to save: the error is written in both panels.
      client.saveSettingsError = 'disk full';
      await openSettingsTab(tester, 'Display and themes');
      expectReadableFocus(tester);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.textContaining('could not be saved'), findsOneWidget);
      expectReadableFocus(tester);
      await openSettingsTab(tester, 'Subtitles');
      expectReadableFocus(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(find.textContaining('could not be saved'), findsOneWidget);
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
      // Written, not only drawn. Each row has its switch.
      expect(inRow('Speech', 'Off'), findsOneWidget);
      expectReadableFocus(tester);

      await press(tester, LogicalKeyboardKey.enter);
      expect(settings.speech, isTrue);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Speech')),
        isSemantics(hasToggledState: true, isToggled: true),
      );
      expect(inRow('Speech', 'On'), findsOneWidget);
      expect(announced, ['Setting applied.']);

      await press(tester, LogicalKeyboardKey.enter);
      expect(settings.speech, isFalse);
      expect(inRow('Speech', 'Off'), findsOneWidget);
      semantics.dispose();
    },
    variant: windows,
  );

  group('Reduce animations', () {
    /// What every screen reads, here from the Settings page.
    bool animationsOff(WidgetTester tester) =>
        MediaQuery.disableAnimationsOf(tester.element(row('Speech')));

    testWidgets(
      'a switch below Speech, off by default, applies to the whole app at once',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final settings = DeviceSettings();
        await openSettingsScreen(tester, settings: settings);
        final announced = recordAnnouncements(tester);
        expect(animationsOff(tester), isFalse);

        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focused(tester, row('Reduce animations')), isTrue);
        expect(
          tester.getSemantics(find.bySemanticsLabel('Reduce animations')),
          isSemantics(
            hint:
                'Nothing moves in the interface: every change is instant. '
                'The controls of the player stay on screen instead of hiding by themselves.',
            hasToggledState: true,
            isToggled: false,
            isButton: false,
            isFocused: true,
          ),
        );
        expect(inRow('Reduce animations', 'Off'), findsOneWidget);
        expectReadableFocus(tester);

        await press(tester, LogicalKeyboardKey.enter);
        expect(settings.reduceAnimations, isTrue);
        expect(animationsOff(tester), isTrue);
        expect(inRow('Reduce animations', 'On'), findsOneWidget);
        expect(inRow('Speech', 'Off'), findsOneWidget);
        expect(announced, ['Setting applied.']);
        expect(focused(tester, row('Reduce animations')), isTrue);

        await press(tester, LogicalKeyboardKey.enter);
        expect(settings.reduceAnimations, isFalse);
        expect(animationsOff(tester), isFalse);
        semantics.dispose();
      },
      variant: windows,
    );

    testWidgets('on from the last run, it applies from the first screen', (
      tester,
    ) async {
      await tester.pumpWidget(
        SalonApp(
          client: FakeClient(),
          settings: DeviceSettings(reduceAnimations: true),
        ),
      );
      // « Who is watching? », before a profile is chosen.
      expect(
        MediaQuery.disableAnimationsOf(
          tester.element(find.byType(ProfilesPage)),
        ),
        isTrue,
      );
      await tester.pumpAndSettle();
    }, variant: windows);

    testWidgets('the setting of the system alone stops the animations too', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final settings = DeviceSettings();
      await openSettingsScreen(tester, settings: settings);

      expect(animationsOff(tester), isTrue);
      // The switch is the choice made in DVL, not the one of the system.
      expect(settings.reduceAnimations, isFalse);
      expect(inRow('Reduce animations', 'Off'), findsOneWidget);
    }, variant: windows);
  });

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
    'the speech names a dialog by its title, then reads the row the focus comes back to',
    (tester) async {
      final spoken = <String>[];
      await openSettingsScreen(
        tester,
        settings: DeviceSettings(speech: true),
        spoken: spoken,
      );
      await openSettingsTab(tester, 'Devices and remote');
      await press(tester, LogicalKeyboardKey.arrowDown);
      spoken.clear();

      await press(tester, LogicalKeyboardKey.enter);
      expect(spoken, ['Revoke Pixel 8? Cancel, button']);
      spoken.clear();

      // The page is hidden from the semantics until the dialog has faded out.
      await press(tester, LogicalKeyboardKey.escape);
      expect(spoken, ['Settings. Revoke Pixel 8, 1 of 2, button, ID d1']);
    },
    variant: windows,
  );

  for (final name in ['Speech', 'Reduce animations']) {
    testWidgets('« $name » that cannot be saved is written and announced, and '
        'still applies', (tester) async {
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
      if (name == 'Reduce animations') {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(focused(tester, row(name)), isTrue);
      final announced = recordAnnouncements(tester);

      await tester.runAsync(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(settings.speech, name == 'Speech');
      expect(settings.reduceAnimations, name == 'Reduce animations');
      expect(
        MediaQuery.disableAnimationsOf(tester.element(row(name))),
        settings.reduceAnimations,
      );
      expect(inRow(name, 'On'), findsOneWidget);
      expect(await statusLine(tester, 'could not be saved'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(announced.single, startsWith('The setting could not be saved'));
    }, variant: windows);
  }

  group('Voice, speed and volume of the speech', () {
    const zira = (name: 'Microsoft Zira Desktop', label: 'Zira');
    const david = (name: 'Microsoft David Desktop', label: 'David');
    Future<List<SpeechVoice>> twoVoices() async => [zira, david];

    testWidgets(
      'shown under the switch only while the speech is on, with their values kept, the focus on the switch',
      (tester) async {
        final settings = DeviceSettings(
          voiceOptions: const VoiceOptions(speed: SpeechSpeed.fast, volume: 70),
        );
        await openSettingsScreen(
          tester,
          settings: settings,
          spoken: [],
          voices: twoVoices,
        );
        for (final name in ['Voice', 'Speed', 'Volume']) {
          expect(find.text(name), findsNothing);
        }

        await press(tester, LogicalKeyboardKey.enter); // on
        for (final text in [
          'Voice',
          'Automatic',
          'Speed',
          'Fast',
          'Volume',
          '70 %',
        ]) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        expect(focused(tester, row('Speech')), isTrue);
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focused(tester, row('Voice')), isTrue);
        await press(tester, LogicalKeyboardKey.arrowUp);

        await press(tester, LogicalKeyboardKey.enter); // off
        expect(focused(tester, row('Speech')), isTrue);
        for (final name in ['Voice', 'Speed', 'Volume']) {
          expect(find.text(name), findsNothing);
        }
        // The arrows never reach a hidden row.
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          isNot(startsWith('Speech ')),
        );
        expect(
          settings.voiceOptions,
          const VoiceOptions(speed: SpeechSpeed.fast, volume: 70),
        );
      },
      variant: windows,
    );

    testWidgets(
      'Left and Right change each value at once, saved and heard with the new voice, speed and volume',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final settings = DeviceSettings(speech: true);
        final heard = <String>[];
        // What the voice is given, with the options it reads them with.
        Future<void> speak(String text) async {
          final o = settings.voiceOptions;
          heard.add(
            '${o.voice ?? 'automatic'}|${o.speed.name}|${o.volume}|$text',
          );
        }

        await openSettingsScreen(
          tester,
          settings: settings,
          speak: speak,
          voices: twoVoices,
        );
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(
          tester.getSemantics(row('Voice')),
          isSemantics(
            label: 'Voice',
            value: 'Automatic',
            increasedValue: 'Zira',
            isSlider: true,
            isFocused: true,
            hasIncreaseAction: true,
          ),
        );
        expect(heard.last, 'automatic|normal|100|Voice, Automatic, slider');
        expectReadableFocus(tester);

        await press(tester, LogicalKeyboardKey.arrowRight);
        expect(settings.voiceOptions.voice, zira.name);
        expect(focused(tester, row('Voice')), isTrue);
        expect(
          heard.last,
          '${zira.name}|normal|100|Voice: Zira. Setting applied.',
        );
        expect(
          tester.getSemantics(row('Voice')),
          isSemantics(
            value: 'Zira',
            increasedValue: 'David',
            decreasedValue: 'Automatic',
          ),
        );

        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.arrowRight);
        expect(settings.voiceOptions.speed, SpeechSpeed.fast);
        expect(
          heard.last,
          '${zira.name}|fast|100|Speed: Fast. Setting applied.',
        );

        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(
          tester.getSemantics(row('Volume')),
          isSemantics(
            label: 'Volume',
            hint: 'The volume of the speech alone: the films keep theirs.',
            value: '100 %',
            decreasedValue: '90 %',
            isSlider: true,
          ),
        );
        await press(tester, LogicalKeyboardKey.arrowRight); // the end: nothing
        await press(tester, LogicalKeyboardKey.arrowLeft);
        expect(settings.voiceOptions.volume, 90);
        expect(
          focused(tester, row('Volume')),
          isTrue,
        ); // Left did not go to the tab
        expect(
          heard.last,
          '${zira.name}|fast|90|Volume: 90 %. Setting applied.',
        );
        expect(
          settings.voiceOptions,
          VoiceOptions(voice: zira.name, speed: SpeechSpeed.fast, volume: 90),
        );
        semantics.dispose();
      },
      variant: windows,
    );

    testWidgets(
      'with no English voice, Automatic alone, and the description says where to add one',
      (tester) async {
        await openSettingsScreen(
          tester,
          settings: DeviceSettings(speech: true),
          spoken: [],
          voices: () async => const [],
        );
        expect(find.text('Automatic'), findsOneWidget);
        expect(
          find.text(
            'No English voice is installed: one can be added in the settings of the system.',
          ),
          findsOneWidget,
        );
        final choices = tester.getSemantics(row('Voice'));
        expect(
          choices,
          isSemantics(value: 'Automatic', hasIncreaseAction: false),
        );
      },
      variant: windows,
    );

    testWidgets('a list that cannot be read gives Automatic alone', (
      tester,
    ) async {
      final settings = DeviceSettings(
        speech: true,
        voiceOptions: VoiceOptions(voice: david.name),
      );
      await openSettingsScreen(
        tester,
        settings: settings,
        spoken: [],
        voices: () async => throw const FormatException('not UTF-8'),
      );
      expect(find.text('Automatic'), findsOneWidget);
      expect(find.text(david.name), findsNothing);
      expect(settings.voiceOptions.voice, david.name); // stays saved
    }, variant: windows);

    testWidgets(
      'the rows do not wait for the list, and the focus stays when it comes',
      (tester) async {
        final list = Completer<List<SpeechVoice>>();
        await openSettingsScreen(
          tester,
          settings: DeviceSettings(
            voiceOptions: VoiceOptions(voice: david.name),
          ),
          spoken: [],
          voices: () => list.future,
        );
        await press(tester, LogicalKeyboardKey.enter); // on
        // The saved voice, by its name, until the list comes.
        expect(find.text(david.name), findsOneWidget);
        expect(find.textContaining('No English voice'), findsNothing);
        expect(focused(tester, row('Speech')), isTrue);

        list.complete([zira, david]);
        await tester.pumpAndSettle();
        expect(find.text('David'), findsOneWidget);
        expect(focused(tester, row('Speech')), isTrue);
      },
      variant: windows,
    );

    testWidgets(
      'a saved voice that is no longer installed shows « Automatic », the voice heard, and stays saved',
      (tester) async {
        final settings = DeviceSettings(
          speech: true,
          voiceOptions: const VoiceOptions(voice: 'Microsoft Hazel Desktop'),
        );
        await openSettingsScreen(
          tester,
          settings: settings,
          spoken: [],
          voices: twoVoices,
        );
        expect(find.text('Automatic'), findsOneWidget);
        expect(find.textContaining('Hazel'), findsNothing);
        expect(settings.voiceOptions.voice, 'Microsoft Hazel Desktop');

        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.arrowRight);
        expect(settings.voiceOptions.voice, zira.name);
      },
      variant: windows,
    );

    testWidgets(
      'a value that cannot be saved still applies, and why is written and announced',
      (tester) async {
        final dir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('dvl_settings'),
        );
        addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));
        final blocker = File('${dir!.path}${Platform.pathSeparator}dvl');
        await tester.runAsync(() => blocker.writeAsString(''));
        final settings = DeviceSettings(
          speech: true,
          file: File('${blocker.path}${Platform.pathSeparator}device.json'),
        );
        await openSettingsScreen(
          tester,
          settings: settings,
          spoken: [],
          voices: twoVoices,
        );
        final announced = recordAnnouncements(tester);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.arrowDown);

        await tester.runAsync(() async {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          // Until the file system has refused the save.
          for (var i = 0; announced.isEmpty && i < 50; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        });
        await tester.pumpAndSettle();

        expect(settings.voiceOptions.speed, SpeechSpeed.fast);
        expect(await statusLine(tester, 'could not be saved'), findsOneWidget);
        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(
          announced.single,
          startsWith('Speed: Fast. The setting could not be saved'),
        );
        expect(focused(tester, row('Speed')), isTrue);
      },
      variant: windows,
    );

    testWidgets('a long voice name wraps at 150 % text, without overflow', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const long =
          'Eloquence Reed English (United States) for screen readers, high quality';
      await openSettingsScreen(
        tester,
        settings: DeviceSettings(
          speech: true,
          voiceOptions: const VoiceOptions(voice: long),
        ),
        spoken: [],
        voices: () async => const [(name: long, label: long)],
      );
      // The tab list of Settings overflows at 150 % with the square letters of the test font, with
      // or without these rows (known limits): the rows are checked by their geometry.
      tester.takeException();
      await tester.ensureVisible(row('Voice'));
      await tester.pumpAndSettle();

      final voiceRow = tester.getRect(row('Voice'));
      final value = tester.getRect(find.text(long));
      final name = tester.getRect(find.text('Voice'));
      expect(value.height, greaterThan(name.height)); // wrapped
      expect(value.left, greaterThan(name.right));
      for (final part in [
        find.descendant(of: row('Voice'), matching: find.byType(Text)),
        find.descendant(of: row('Voice'), matching: find.byType(Icon)),
      ]) {
        for (final element in part.evaluate()) {
          final rect = tester.getRect(find.byWidget(element.widget));
          expect(
            voiceRow.contains(rect.topLeft) &&
                voiceRow.contains(rect.bottomRight - const Offset(1, 1)),
            isTrue,
            reason: '$rect is out of the row $voiceRow',
          );
        }
      }
    }, variant: windows);
  });

  testWidgets('the text of the screen has a contrast of 4.5:1 at least', (
    tester,
  ) async {
    await openSettings(tester, FakeClient());
    final color = DvlTheme.of(tester.element(row('Pair a phone'))).color;

    for (final (text, fill) in [
      (ColorRole.text, ColorRole.surface), // row names
      (ColorRole.textSecondary, ColorRole.surface), // descriptions
      (ColorRole.text, ColorRole.surface2), // the open section
      (ColorRole.accent, ColorRole.background), // section titles
      (
        ColorRole.text,
        ColorRole.background,
      ), // status lines, the other sections
    ]) {
      expect(
        contrast(color(text), color(fill)),
        greaterThanOrEqualTo(4.5),
        reason: '${text.name} on ${fill.name}',
      );
    }
  });

  group('Credits', () {
    const notice =
        'This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by '
        'TMDB.';

    /// The picture of the asset [name], as `SvgPicture.asset` shows it.
    Finder svg(String name) => find.byWidgetPredicate(
      (widget) =>
          widget is SvgPicture &&
          widget.bytesLoader is SvgAssetLoader &&
          (widget.bytesLoader as SvgAssetLoader).assetName == name,
    );

    testWidgets(
      'reached with the arrows: the TMDB logo and the notice, read as one text that is no button',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await openSettingsScreen(tester);
        await openSettingsTab(tester, 'Credits');

        expect(focused(tester, row(notice)), isTrue);
        expect(
          tester.getSemantics(find.bySemanticsLabel('TMDB logo. $notice')),
          isSemantics(
            isFocusable: true,
            isFocused: true,
            isImage: true,
            isButton: false,
          ),
        );
        expectReadableFocus(tester);
        await press(
          tester,
          LogicalKeyboardKey.enter,
        ); // nothing to do: it stays
        expect(focused(tester, row(notice)), isTrue);
        await press(tester, LogicalKeyboardKey.arrowLeft);
        expect(focused(tester, row('Credits')), isTrue);
        semantics.dispose();
      },
      variant: windows,
    );

    testWidgets('the TMDB logo is smaller than the DVL logo of the menu', (
      tester,
    ) async {
      await openSettingsScreen(tester);
      await openSettingsTab(tester, 'Credits');
      final tmdb = tester.getSize(
        svg('assets/credits/tmdb-alt-short-blue.svg'),
      );
      final dvl = tester.getSize(svg('assets/logo/dvl-symbole-dark.svg'));
      expect(tmdb.height, lessThan(dvl.height));
    }, variant: windows);

    test(
      'the colours of the TMDB logo stand out on the rows of every theme',
      () {
        Color hex(String digits) => Color(int.parse('ff$digits', radix: 16));
        final logo = File('assets/credits/tmdb-alt-short-blue.svg')
            .readAsStringSync();
        final stops = [
          for (final m in RegExp(
            'stop-color="#([0-9a-f]{6})"',
          ).allMatches(logo))
            hex(m[1]!),
        ];
        expect(
          stops,
          hasLength(3),
        ); // the gradient of the logo, as TMDB gives it
        final themes = Directory('assets/themes').listSync().whereType<File>();
        expect(themes, hasLength(greaterThanOrEqualTo(2)));
        for (final file in themes) {
          final colors =
              (jsonDecode(file.readAsStringSync()) as Map)['color'] as Map;
          final surface = hex((colors['surface'] as String).substring(1));
          for (final stop in stops) {
            expect(
              contrast(stop, surface),
              greaterThanOrEqualTo(3), // a graphic (WCAG 1.4.11)
              reason: '${file.path}: $stop',
            );
          }
        }
      },
    );
  });

  group('Subtitles', () {
    /// The text of the preview line.
    Text preview(WidgetTester tester) =>
        tester.widget<Text>(find.text('The subtitles will look like this.'));

    testWidgets(
      'four value pickers with the values of the profile, the focus on Size, and a preview',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await openSettings(tester, FakeClient());
        await openSettingsTab(tester, 'Subtitles');

        expect(find.text('SUBTITLES'), findsOneWidget);
        expect(focused(tester, row('Size')), isTrue);
        for (final value in ['100 %', 'White', 'Translucent box', '0 s']) {
          expect(find.text(value), findsOneWidget);
        }
        expect(
          tester.getSemantics(row('Size')),
          isSemantics(
            label: 'Size',
            value: '100 %',
            increasedValue: '125 %',
            decreasedValue: '75 %',
            isSlider: true,
            isFocused: true,
            hasIncreaseAction: true,
            hasDecreaseAction: true,
          ),
        );
        expect(
          tester.getSemantics(row('Delay')),
          isSemantics(
            label: 'Delay',
            value: 'No delay',
            increasedValue: '0.1 seconds later',
            decreasedValue: '0.1 seconds earlier',
            isSlider: true,
          ),
        );
        expect(preview(tester).style?.fontSize, 40);
        expect(preview(tester).style?.color, SubtitleColor.white.color);
        semantics.dispose();
      },
      variant: windows,
    );

    testWidgets(
      'Left and Right change a value at once, announced and saved for the profile, the focus kept',
      (tester) async {
        final announced = recordAnnouncements(tester);
        final client = FakeClient();
        await openSettings(tester, client);
        await openSettingsTab(tester, 'Subtitles');

        await press(tester, LogicalKeyboardKey.arrowRight); // Size 125 %
        expect(
          focused(tester, row('Size')),
          isTrue,
        ); // Right did not leave the row
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.arrowRight); // Yellow
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.arrowRight); // Opaque box
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.arrowLeft); // -0.1 s
        expect(
          focused(tester, row('Delay')),
          isTrue,
        ); // Left did not go to the tab

        expect(
          announced,
          containsAllInOrder([
            'Size: 125 %. Setting applied.',
            'Text colour: Yellow. Setting applied.',
            'Background: Opaque box. Setting applied.',
            'Delay: 0.1 seconds earlier. Setting applied.',
          ]),
        );
        expect(
          client.subtitleStyles[1],
          const SubtitleStyle(
            size: 125,
            color: SubtitleColor.yellow,
            background: SubtitleBackground.opaque,
            delay: Duration(milliseconds: -100),
          ),
        );
        expect(find.text('-0.1 s'), findsOneWidget);
        expect(preview(tester).style?.fontSize, 50);
        expect(preview(tester).style?.color, SubtitleColor.yellow.color);
        final box =
            tester
                    .widget<DecoratedBox>(
                      find
                          .ancestor(
                            of: find.text('The subtitles will look like this.'),
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration;
        expect(box.color, SubtitleBackground.opaque.color);

        // Back goes to the tab, as from any row.
        await press(tester, LogicalKeyboardKey.escape);
        expect(focused(tester, row('Subtitles')), isTrue);
      },
      variant: windows,
    );

    testWidgets(
      'a value stops at its end: Left at 75 % keeps it and the focus',
      (tester) async {
        final client = FakeClient()
          ..subtitleStyles[1] = const SubtitleStyle(size: 75);
        await openSettings(tester, client);
        await openSettingsTab(tester, 'Subtitles');

        await press(tester, LogicalKeyboardKey.arrowLeft);

        expect(find.text('75 %'), findsOneWidget);
        expect(focused(tester, row('Size')), isTrue);
        expect(
          find.descendant(
            of: row('Size'),
            matching: find.byIcon(Icons.chevron_left),
          ),
          findsNothing,
        );
      },
      variant: windows,
    );

    testWidgets('no background: the text gets a black outline', (tester) async {
      final client = FakeClient()
        ..subtitleStyles[1] = const SubtitleStyle(
          background: SubtitleBackground.none,
        );
      await openSettings(tester, client);
      await openSettingsTab(tester, 'Subtitles');

      expect(find.text('None'), findsOneWidget);
      expect(preview(tester).style?.shadows, isNotEmpty);
    }, variant: windows);

    testWidgets(
      'a style the daemon cannot save stays applied, and the refusal is written and read out',
      (tester) async {
        final announced = recordAnnouncements(tester);
        final client = FakeClient()..saveSettingsError = 'disk full';
        await openSettings(tester, client);
        await openSettingsTab(tester, 'Subtitles');

        await press(tester, LogicalKeyboardKey.arrowRight);

        const message = 'The subtitle style could not be saved: disk full';
        expect(find.text(message), findsOneWidget);
        expect(announced, contains(message));
        expect(find.text('125 %'), findsOneWidget);
        expect(focused(tester, row('Size')), isTrue);
      },
      variant: windows,
    );

    testWidgets('the style saved for the profile is shown from the start', (
      tester,
    ) async {
      await openSettings(
        tester,
        FakeClient()
          ..subtitleStyles[1] = const SubtitleStyle(
            size: 150,
            color: SubtitleColor.cream,
            delay: Duration(milliseconds: 1500),
          ),
      );
      await openSettingsTab(tester, 'Subtitles');
      expect(find.text('150 %'), findsOneWidget);
      expect(find.text('Cream'), findsOneWidget);
      expect(find.text('+1.5 s'), findsOneWidget);
    }, variant: windows);

    testWidgets('a daemon that cannot say gives the default style', (
      tester,
    ) async {
      await openSettings(tester, FakeClient()..settingsError = 'offline');
      await openSettingsTab(tester, 'Subtitles');
      expect(find.text('100 %'), findsOneWidget);
      expect(find.text('White'), findsOneWidget);
    }, variant: windows);
  });

  group('Display and themes', () {
    /// The background of the screen now.
    Color background(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(SettingsPage)))
            .scaffoldBackgroundColor;

    final repere = ThemeCatalog.shipped['repere'];
    final veillee = ThemeCatalog.shipped.defaultTheme;

    testWidgets(
      'lists the themes by name, the one shown selected and marked « Active »',
      (tester) async {
        await openSettings(tester, FakeClient());
        await openSettingsTab(tester, 'Display and themes');

        expect(find.text('THEMES'), findsOneWidget);
        expect(focused(tester, row(veillee.name)), isTrue);
        expect(
          tester.getSemantics(
            find.bySemanticsLabel('Theme ${veillee.name}, 1 of 2'),
          ),
          isSemantics(isButton: true, isSelected: true, hasTapAction: true),
        );
        expect(
          tester.getSemantics(
            find.bySemanticsLabel('Theme ${repere.name}, 2 of 2'),
          ),
          isSemantics(isButton: true, isSelected: false, hasTapAction: true),
        );
        expect(find.text('Active'), findsOneWidget);
        expect(background(tester), veillee.color(ColorRole.background));
      },
      variant: windows,
    );

    testWidgets(
      'Enter switches the whole app at once, announced, saved for the profile, the focus kept',
      (tester) async {
        final announced = recordAnnouncements(tester);
        final client = FakeClient();
        await openSettings(tester, client);
        await openSettingsTab(tester, 'Display and themes');

        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.enter);

        expect(background(tester), repere.color(ColorRole.background));
        expect(
          DvlTheme.of(tester.element(row(repere.name))).color(ColorRole.accent),
          repere.color(ColorRole.accent),
        );
        expect(announced, contains('Setting applied.'));
        expect(client.themes, {1: 'repere'});
        expect(focused(tester, row(repere.name)), isTrue);
        expect(
          tester.getSemantics(
            find.bySemanticsLabel('Theme ${repere.name}, 2 of 2'),
          ),
          isSemantics(isButton: true, isSelected: true, hasTapAction: true),
        );

        // The arrows still work from the row: the focus was not lost by the switch.
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focused(tester, row(veillee.name)), isTrue);
      },
      variant: windows,
    );

    testWidgets(
      'a theme the daemon cannot save stays shown, and the refusal is written and read out',
      (tester) async {
        final announced = recordAnnouncements(tester);
        final client = FakeClient()..saveSettingsError = 'disk full';
        await openSettings(tester, client);
        await openSettingsTab(tester, 'Display and themes');

        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.enter);

        const message = 'The theme could not be saved: disk full';
        expect(find.text(message), findsOneWidget);
        expect(announced, contains(message));
        expect(background(tester), repere.color(ColorRole.background));
        expect(focused(tester, row(repere.name)), isTrue);
      },
      variant: windows,
    );

    testWidgets(
      'the other rows have no selected state: only a list of choices has one',
      (tester) async {
        await openSettings(tester, FakeClient());
        expect(
          tester.getSemantics(find.bySemanticsLabel('Pair a phone')),
          isSemantics(isButton: true, hasSelectedState: false),
        );
      },
      variant: windows,
    );

    testWidgets(
      'a theme chosen while the theme of the profile is still read is not undone by the answer',
      (tester) async {
        final client = _Gated();
        await openSettings(tester, client);
        await openSettingsTab(tester, 'Display and themes');
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.enter); // Repère

        client.read.complete('veillee'); // the answer read at start comes late
        await tester.pumpAndSettle();
        expect(background(tester), repere.color(ColorRole.background));
      },
      variant: windows,
    );

    testWidgets(
      'two quick choices are saved in order, and only the last one reports a refusal',
      (tester) async {
        final client = _Gated()..read.complete('veillee');
        await openSettings(tester, client);
        await openSettingsTab(tester, 'Display and themes');
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.enter); // Repère, its save waits
        await press(tester, LogicalKeyboardKey.arrowUp);
        await press(tester, LogicalKeyboardKey.enter); // Veillée
        expect(client.saving, ['repere']); // the second waits for the first

        client.saves.removeAt(0).completeError(DaemonException('busy'));
        await tester.pumpAndSettle();
        expect(find.textContaining('could not be saved'), findsNothing);
        expect(client.saving, ['repere', 'veillee']);
        client.saves.removeAt(0).complete();
        await tester.pumpAndSettle();
        expect(client.themes, {1: 'veillee'});
        expect(background(tester), veillee.color(ColorRole.background));
      },
      variant: windows,
    );

    testWidgets('the theme saved for the profile is shown from the start', (
      tester,
    ) async {
      await openSettings(tester, FakeClient()..themes[1] = 'repere');
      expect(background(tester), repere.color(ColorRole.background));
    }, variant: windows);

    testWidgets(
      'a theme that no longer exists, or a daemon that cannot say, gives the default theme',
      (tester) async {
        await openSettings(tester, FakeClient()..themes[1] = 'removed-since');
        expect(background(tester), veillee.color(ColorRole.background));

        await tester.pumpWidget(const SizedBox()); // the app starts again
        await openSettings(tester, FakeClient()..settingsError = 'offline');
        expect(background(tester), veillee.color(ColorRole.background));
      },
      variant: windows,
    );
  });
}

/// A daemon that answers the theme of the profile, and each save, when the test says so.
class _Gated extends FakeClient {
  final read = Completer<String>();
  final saves = <Completer<void>>[];

  /// The themes whose save started, in order.
  final saving = <String>[];

  @override
  Future<String> profileTheme(int id) => read.future;

  @override
  Future<void> saveProfileTheme(int id, String theme) async {
    saving.add(theme);
    final done = Completer<void>();
    saves.add(done);
    await done.future;
    themes[id] = theme;
  }
}
