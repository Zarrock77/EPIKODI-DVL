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

  test('no file yet: the defaults, speech off', () async {
    final settings = await DeviceSettings.load(file);
    expect(settings.speech, isFalse);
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
      expect(await file.readAsString(), '{"speech":true}');
      expect((await DeviceSettings.load(file)).speech, isTrue);

      await settings.setSpeech(true); // no change: nothing written, nobody told
      expect(notified, 1);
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
