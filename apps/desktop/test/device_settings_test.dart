import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/speech.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dvl_device');
    file = File(
      '${dir.path}${Platform.pathSeparator}dvl${Platform.pathSeparator}device.json',
    );
  });
  tearDown(() => dir.delete(recursive: true));

  Future<void> write(String json) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(json);
  }

  test('no file yet: the defaults, speech off', () async {
    final settings = await DeviceSettings.load(file);
    expect(settings.speech, isFalse);
    expect(settings.voiceOptions, const VoiceOptions());
    expect(settings.voiceOptions.voice, isNull); // the automatic choice
    expect(settings.voiceOptions.speed, SpeechSpeed.normal);
    expect(settings.voiceOptions.volume, 100);
    expect(settings.file, file);
  });

  test(
    'a change is saved, folder included, and read at the next start',
    () async {
      final settings = await DeviceSettings.load(file);
      var notified = 0;
      settings.addListener(() => notified++);

      await settings.setSpeech(true);
      expect(notified, 1);
      expect(
        await file.readAsString(),
        '{"speech":true,"speed":"normal","volume":100}',
      );
      expect((await DeviceSettings.load(file)).speech, isTrue);

      await settings.setSpeech(true); // no change: nothing written, nobody told
      expect(notified, 1);

      const options = VoiceOptions(
        voice: 'Microsoft Zira Desktop',
        speed: SpeechSpeed.fast,
        volume: 60,
      );
      await settings.setVoiceOptions(options);
      expect(notified, 2);
      expect(settings.voiceOptions, options);
      final read = await DeviceSettings.load(file);
      expect(read.speech, isTrue);
      expect(read.voiceOptions, options);

      await settings.setVoiceOptions(options); // no change
      expect(notified, 2);
    },
  );

  test('quick changes are saved in order, and none of them fails', () async {
    final settings = DeviceSettings(speech: true, file: file);
    final saves = <Future<void>>[];
    // Left held on « Volume », without waiting for the saves.
    for (final volume in speechVolumes.reversed.skip(1)) {
      final options = VoiceOptions(
        voice: volume % 20 == 0 ? 'Microsoft Zira Desktop' : null,
        volume: volume,
      );
      saves.add(settings.setVoiceOptions(options));
      // Already whole in the file: the next change cannot mix with it.
      final saved = jsonDecode(file.readAsStringSync()) as Map;
      expect((saved['voice'], saved['volume']), (options.voice, volume));
    }
    await Future.wait(saves);
    final read = await DeviceSettings.load(file);
    expect(read.speech, isTrue);
    expect(read.voiceOptions, const VoiceOptions(volume: 10));
  });

  test(
    'switching the speech keeps the voice, the speed and the volume',
    () async {
      await write(
        '{"speech":true,"voice":"Microsoft David Desktop","speed":"slow","volume":30}',
      );
      final settings = await DeviceSettings.load(file);
      await settings.setSpeech(false);
      final read = await DeviceSettings.load(file);
      expect(read.speech, isFalse);
      expect(
        read.voiceOptions,
        const VoiceOptions(
          voice: 'Microsoft David Desktop',
          speed: SpeechSpeed.slow,
          volume: 30,
        ),
      );
    },
  );

  test(
    'the file of an older version, with the speech alone, keeps it',
    () async {
      await write('{"speech":true}');
      final settings = await DeviceSettings.load(file);
      expect(settings.speech, isTrue);
      expect(settings.voiceOptions, const VoiceOptions());
    },
  );

  test(
    'an unknown or missing value gives its default, the others are kept',
    () async {
      for (final (json, expected) in [
        (
          '{"speech":true,"speed":"warp","volume":50}',
          const VoiceOptions(volume: 50),
        ),
        (
          '{"speed":"fast","volume":0}',
          const VoiceOptions(speed: SpeechSpeed.fast),
        ),
        ('{"volume":150}', const VoiceOptions()),
        ('{"volume":35}', const VoiceOptions()),
        ('{"volume":"80"}', const VoiceOptions()),
        ('{"voice":42,"speed":null}', const VoiceOptions()),
        ('{"voice":""}', const VoiceOptions()),
      ]) {
        await write(json);
        expect(
          (await DeviceSettings.load(file)).voiceOptions,
          expected,
          reason: json,
        );
      }
    },
  );

  test('an unreadable file gives the defaults: the app still starts', () async {
    await file.parent.create(recursive: true);
    await file.writeAsString('not json');
    expect((await DeviceSettings.load(file)).speech, isFalse);
    await file.writeAsString('[true]');
    expect((await DeviceSettings.load(file)).speech, isFalse);
  });

  test('the file is in the configuration folder of the user', () {
    final path = DeviceSettings.defaultFile({
      'APPDATA': r'C:\Users\camille\AppData\Roaming',
      'XDG_CONFIG_HOME': '/home/camille/.config-custom',
      'HOME': '/home/camille',
    }).path;
    expect(
      path,
      Platform.isWindows
          ? r'C:\Users\camille\AppData\Roaming\DVL\device.json'
          : '/home/camille/.config-custom/dvl/device.json',
    );
    if (!Platform.isWindows) {
      expect(
        DeviceSettings.defaultFile({'HOME': '/home/camille'}).path,
        '/home/camille/.config/dvl/device.json',
      );
    }
  });
}
