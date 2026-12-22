import 'dart:convert';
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
    final voice = WindowsVoice(() => const VoiceOptions(), silent: true);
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

  // A change of voice and speed between two sentences, without a restart; a voice that is not
  // installed gives the automatic one.
  test(
    'the Windows voice takes the options of each sentence, silently',
    () async {
      var options = const VoiceOptions();
      final voice = WindowsVoice(() => options, silent: true);
      final used = <String>[];
      voice.used.listen(used.add);
      Future<void> say(VoiceOptions next) async {
        options = next;
        final count = used.length;
        await voice.speak('Home, link');
        while (used.length == count) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }

      final installed = await voice.englishVoices();
      expect(
        installed.map((v) => v.label),
        everyElement(isNot(contains('Microsoft'))),
      );

      await say(const VoiceOptions());
      final automatic = used.last.split('|').first;
      expect(used.last, '$automatic|0|0');
      if (installed.isNotEmpty) {
        final chosen = installed.last.name;
        await say(
          VoiceOptions(voice: chosen, speed: SpeechSpeed.fast, volume: 50),
        );
        expect(used.last, '$chosen|3|0');
      }
      await say(
        const VoiceOptions(
          voice: 'Microsoft Nobody Desktop',
          speed: SpeechSpeed.verySlow,
        ),
      );
      expect(used.last, '$automatic|-5|0');
      await say(const VoiceOptions());
      expect(used.last, '$automatic|0|0');
      await voice.close().timeout(const Duration(seconds: 10));
    },
    skip: Platform.isWindows ? false : 'the Windows voice only',
  );

  test('the Windows voice names keep their accents', () async {
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      '${WindowsVoice.utf8Output}\n'
          r'$out.WriteLine("Andr$([char]0xE9)")',
    ], stdoutEncoding: utf8);
    expect(result.stderr, isEmpty);
    expect((result.stdout as String).trim(), 'André');
  }, skip: Platform.isWindows ? false : 'the Windows voice only');

  test('a Windows voice is shown by its short name', () {
    expect(windowsVoiceLabel('Microsoft Zira Desktop'), 'Zira');
    expect(windowsVoiceLabel('Microsoft David'), 'David');
    expect(windowsVoiceLabel('Eloquence Reed'), 'Eloquence Reed');
  });

  group('speech-dispatcher', () {
    const zira = (name: 'English (America)', label: 'English (America)');

    test('is asked for an English voice, at the speed and the volume of the system', () {
      expect(
        speechDispatcherArguments('Home, link', const VoiceOptions(), [zira]),
        ['--language', 'en', '--', 'Home, link'],
      );
    });

    test('is given the voice, the rate and the volume chosen', () {
      expect(
        speechDispatcherArguments(
          'Home, link',
          VoiceOptions(voice: zira.name, speed: SpeechSpeed.fast, volume: 10),
          [zira],
        ),
        [
          '--synthesis-voice',
          'English (America)',
          '--rate',
          '30',
          '--volume',
          '-80',
          '--',
          'Home, link',
        ],
      );
      expect(
        speechDispatcherArguments(
          'Home',
          const VoiceOptions(speed: SpeechSpeed.verySlow, volume: 50),
          const [],
        ),
        ['--language', 'en', '--rate', '-60', '--volume', '0', '--', 'Home'],
      );
    });

    test('a voice that is no longer installed gives the automatic choice', () {
      expect(
        speechDispatcherArguments(
          'Home',
          VoiceOptions(voice: zira.name),
          const [],
        ),
        ['--language', 'en', '--', 'Home'],
      );
    });

    test('lists the English voices of its output once each', () {
      const output = '''
                     NAME                 LANGUAGE                  VARIANT
                Afrikaans                       af                     none
        English (America)                    en-US                     none
        English (America)                    en-US                     klatt
  English (Great Britain)                       en                     none
               en-scottish                   en_GB                     none
                   French                    fr-FR                     none
     Englishvoicenamelongerthan25characters                    en-us                     none
''';
      expect(speechDispatcherVoices(output).map((v) => v.name), [
        'English (America)',
        'English (Great Britain)',
        'en-scottish',
        'Englishvoicenamelongerthan25characters',
      ]);
      expect(speechDispatcherVoices(''), isEmpty);
    });

    // The voices of the Pico module, in the columns `spd-say` prints for every module (25 characters
    // each): both come from the sources of speech-dispatcher.
    final pico =
        [
              ('NAME', 'LANGUAGE', 'VARIANT'),
              ('samantha', 'en-US', 'none'),
              ('serena', 'en-GB', 'none'),
              ('sabrina', 'de-DE', 'none'),
              ('virginie', 'fr-FR', 'none'),
            ]
            .map(
              (v) =>
                  '${v.$1.padLeft(25)}${v.$2.padLeft(25)}${v.$3.padLeft(25)}\n',
            )
            .join();

    test('lists the English voices of another engine', () {
      expect(speechDispatcherVoices(pico).map((v) => v.name), [
        'samantha',
        'serena',
      ]);
      expect(speechDispatcherVoices('Failed to get voice list.\n'), isEmpty);
    });

    /// What `spd-say` is run with to read « Home » with [voice], when it answers [list] for its voices.
    Future<List<String>> runs(String voice, String Function() list) async {
      final commands = <String>[];
      await SpeechDispatcherVoice(
        () => VoiceOptions(voice: voice),
        run: (command, arguments) async {
          commands.add([command, ...arguments].join(' '));
          final asked = arguments.first == '--list-synthesis-voices';
          return ProcessResult(0, 0, asked ? list() : '', '');
        },
      ).speak('Home');
      return commands;
    }

    test('reads with the voice chosen, or the automatic one when it is not in the list', () async {
      expect(await runs('serena', () => pico), [
        'spd-say --list-synthesis-voices',
        'spd-say --cancel',
        'spd-say --synthesis-voice serena -- Home',
      ]);
      expect(await runs('English (America)', () => pico), [
        'spd-say --list-synthesis-voices',
        'spd-say --cancel',
        'spd-say --language en -- Home',
      ]);
    });

    test('still reads when the list cannot be read', () async {
      expect(
        await runs('serena', () => throw const FormatException('not UTF-8')),
        [
          'spd-say --list-synthesis-voices',
          'spd-say --cancel',
          'spd-say --language en -- Home',
        ],
      );
    });
  });

  test('every speed has its own rate, Normal none', () {
    for (final rates in [
      SpeechSpeed.values.map((s) => s.windowsRate),
      SpeechSpeed.values.map((s) => s.speechDispatcherRate),
    ]) {
      expect(rates.toList(), orderedEquals([...rates]..sort()));
      expect(rates.toSet(), hasLength(SpeechSpeed.values.length));
    }
    expect(SpeechSpeed.values, hasLength(greaterThanOrEqualTo(4)));
    expect(SpeechSpeed.normal.windowsRate, 0);
    expect(SpeechSpeed.normal.speechDispatcherRate, 0);
    expect(speechVolumes, isNot(contains(0)));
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
