import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart' show VolumeCommand;
import 'package:salon_desktop/speech.dart';

import 'daemon_gate_test.dart' show FakeLauncher;
import 'fake_client.dart';

/// What the built-in speech says for the widget found.
String spokenFor(WidgetTester tester, Finder finder) =>
    describeNode(tester.getSemantics(finder).getSemanticsData());

void main() {
  // The real process, silent. A voice that no longer reads its input does not see it close either.
  test('the Windows voice still reads its input after the first sentence, and stops with the app', () async {
    final voice = WindowsVoice(volume: 0);
    for (final text in ['Home, link', 'Veillée, button', 'Settings, link']) {
      await voice.speak(text);
      // Long enough for the voice to wait for the next line.
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    await voice.close().timeout(const Duration(seconds: 10));
  }, skip: Platform.isWindows ? false : 'the Windows voice only');

  // The app is in English (#446). On a system whose default voice is English already, this cannot
  // tell whether the voice was chosen; the French Windows of the team can.
  test('the Windows voice is English when the system has one, else the default one, silently', () async {
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      '${WindowsVoice.voiceSetup}\n'
          r'$english = @($voice.GetInstalledVoices() | Where-Object { $_.VoiceInfo.Culture.TwoLetterISOLanguageName -eq "en" }).Count -gt 0'
          '\n'
          r'"$english $($voice.Voice.Culture.TwoLetterISOLanguageName)"',
    ]);
    expect(result.stderr, isEmpty);
    final [hasEnglish, language] = (result.stdout as String).trim().split(' ');
    if (hasEnglish == 'True') expect(language, 'en');
  }, skip: Platform.isWindows ? false : 'the Windows voice only');

  test('speech-dispatcher is asked for an English voice', () {
    expect(speechDispatcherArguments('Home, link'), [
      '--language',
      'en',
      '--',
      'Home, link',
    ]);
  });

  testWidgets('says the label, the value, the role, the state and the hint', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            Semantics(
              toggled: true,
              label: 'Speech',
              hint: 'Reads aloud.',
              child: const SizedBox(width: 10, height: 10),
            ),
            Semantics(
              slider: true,
              label: 'Position',
              value: '6:12 of 14:48',
              child: const SizedBox(width: 10, height: 10),
            ),
            Semantics(
              checked: false,
              label: 'Subtitles',
              child: const SizedBox(width: 10, height: 10),
            ),
            Semantics(
              button: true,
              enabled: false,
              label: 'Retry',
              child: const SizedBox(width: 10, height: 10),
            ),
            Semantics(
              textField: true,
              obscured: true,
              label: 'Password',
              value: '••••••',
              child: const SizedBox(width: 10, height: 10),
            ),
          ],
        ),
      ),
    );

    expect(
      spokenFor(tester, find.bySemanticsLabel('Speech')),
      'Speech, switch, on, Reads aloud.',
    );
    expect(
      spokenFor(tester, find.bySemanticsLabel('Position')),
      'Position, 6:12 of 14:48, slider',
    );
    expect(
      spokenFor(tester, find.bySemanticsLabel('Subtitles')),
      'Subtitles, checkbox, not checked',
    );
    expect(
      spokenFor(tester, find.bySemanticsLabel('Retry')),
      'Retry, button, unavailable',
    );
    // A hidden password: not its bullets.
    expect(
      spokenFor(tester, find.bySemanticsLabel('Password')),
      'Password, password field',
    );
    semantics.dispose();
  });

  testWidgets(
    'an error of the startup screen is read, then the title of the screen and the focused button',
    (tester) async {
      final spoken = <String>[];
      await tester.pumpWidget(
        SalonApp(
          client: HttpDaemonClient('http://127.0.0.1:1'), // never called
          start: FakeLauncher(['The daemon did not answer within 30 s.'])
              .ensureRunning,
          settings: DeviceSettings(speech: true),
          speak: (text) async => spoken.add(text),
        ),
      );
      await tester.pumpAndSettle();

      expect(spoken, [
        'The daemon did not answer within 30 s. The daemon is not available. Retry, button',
      ]);
    },
  );

  testWidgets(
    'a volume set from the phone is read, as no key was pressed on the TV',
    (tester) async {
      final link = FakeLink();
      final spoken = <String>[];
      await pumpApp(
        tester,
        SalonApp(
          client: libraryClient(),
          link: link,
          settings: DeviceSettings(speech: true),
          speak: (text) async => spoken.add(text),
        ),
      );
      spoken.clear();

      link.playbackController.add(const VolumeCommand(level: 40, muted: false));
      await tester.pumpAndSettle();
      expect(spoken, ['Volume 40 %']);
    },
    variant: windows,
  );

  testWidgets(
    'a result that comes once its panel is closed is still read (announcerOf)',
    (tester) async {
      final spoken = <String>[];
      await pumpApp(
        tester,
        SalonApp(
          client: libraryClient(),
          settings: DeviceSettings(speech: true),
          speak: (text) async => spoken.add(text),
        ),
      );
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      late void Function(String) announceLater;
      showDialog<void>(
        context: navigator.context,
        builder: (context) {
          announceLater = announcerOf(context);
          return const Dialog(child: Text('Panel'));
        },
      );
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      spoken.clear();

      announceLater('Subtitles: English');
      await tester.pumpAndSettle();
      expect(spoken, ['Subtitles: English']);
    },
    variant: windows,
  );

  testWidgets('with the setting off, nothing is read', (tester) async {
    final spoken = <String>[];
    await pumpApp(
      tester,
      SalonApp(
        client: libraryClient(),
        settings: DeviceSettings(),
        speak: (text) async => spoken.add(text),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();

    expect(spoken, isEmpty);
  }, variant: windows);
}
