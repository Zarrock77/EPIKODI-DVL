import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/device_settings.dart';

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

  test('no file yet: the defaults, everything off', () async {
    final settings = await DeviceSettings.load(file);
    expect(settings.speech, isFalse);
    expect(settings.reduceAnimations, isFalse);
    expect(settings.file, file);
  });

  test(
    'a change is saved, folder included, and read at the next start',
    () async {
      final settings = await DeviceSettings.load(file);
      var notified = 0;
      settings.addListener(() => notified++);

      settings.setSpeech(true);
      expect(notified, 1);
      expect(
        await file.readAsString(),
        '{"speech":true,"reduceAnimations":false}',
      );
      expect((await DeviceSettings.load(file)).speech, isTrue);

      settings.setSpeech(true); // no change: nothing written, nobody told
      expect(notified, 1);
    },
  );

  test('« Reduce animations » is saved and read at the next start', () async {
    (await DeviceSettings.load(file)).setReduceAnimations(true);
    final restarted = await DeviceSettings.load(file);
    expect(restarted.reduceAnimations, isTrue);

    restarted.setReduceAnimations(false);
    expect((await DeviceSettings.load(file)).reduceAnimations, isFalse);
  });

  test('each save keeps the other setting', () async {
    (await DeviceSettings.load(file)).setSpeech(true);
    (await DeviceSettings.load(file)).setReduceAnimations(true);
    var settings = await DeviceSettings.load(file);
    expect((settings.speech, settings.reduceAnimations), (true, true));

    settings.setSpeech(false);
    settings = await DeviceSettings.load(file);
    expect((settings.speech, settings.reduceAnimations), (false, true));
  });

  test('a file of an older version, with the speech alone, is read', () async {
    await file.parent.create(recursive: true);
    await file.writeAsString('{"speech":true}');
    final settings = await DeviceSettings.load(file);
    expect((settings.speech, settings.reduceAnimations), (true, false));
  });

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
