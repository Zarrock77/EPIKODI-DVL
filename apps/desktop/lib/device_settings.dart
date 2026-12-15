import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'speech.dart';

/// The settings of this device, not of a profile: they are needed before a profile is chosen, and
/// even before the daemon answers (its error screen is read out too). Kept in a small JSON file of
/// the user's configuration folder, never on the daemon (see `docs/desktop/settings.md`).
///
/// [speech]: the built-in speech synthesis ([BuiltInSpeech]), off by default; [voiceOptions]: its
/// voice, speed and volume.
class DeviceSettings extends ChangeNotifier {
  /// Settings kept in memory only, unless [file] is given.
  DeviceSettings({
    this._speech = false,
    this._voiceOptions = const VoiceOptions(),
    this.file,
  });

  /// Reads [file]. A missing or unreadable file gives the defaults, and so does each value missing
  /// or unknown: the app always starts, and a file of an older version keeps its values.
  static Future<DeviceSettings> load(File file) async {
    try {
      final json = jsonDecode(await file.readAsString());
      if (json is! Map) return DeviceSettings(file: file);
      return DeviceSettings(
        speech: json['speech'] == true,
        voiceOptions: VoiceOptions(
          voice: switch (json['voice']) {
            final String name when name.isNotEmpty => name,
            _ => null,
          },
          speed:
              SpeechSpeed.values.asNameMap()[json['speed']] ??
              SpeechSpeed.normal,
          volume: switch (json['volume']) {
            final int volume when speechVolumes.contains(volume) => volume,
            _ => 100,
          },
        ),
        file: file,
      );
    } on FileSystemException {
      return DeviceSettings(file: file);
    } on FormatException {
      return DeviceSettings(file: file);
    }
  }

  /// `%APPDATA%\DVL\device.json` on Windows, `$XDG_CONFIG_HOME/dvl/device.json` (by default
  /// `~/.config/dvl/device.json`) elsewhere.
  static File defaultFile([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final appData = env['APPDATA'];
    final folder = Platform.isWindows && appData != null
        ? '$appData${Platform.pathSeparator}DVL'
        : '${env['XDG_CONFIG_HOME'] ?? '${env['HOME']}/.config'}/dvl';
    return File('$folder${Platform.pathSeparator}device.json');
  }

  final File? file;

  bool _speech;
  bool get speech => _speech;

  VoiceOptions _voiceOptions;
  VoiceOptions get voiceOptions => _voiceOptions;

  /// Turns the built-in speech on or off at once, then saves it. Throws a [FileSystemException] when
  /// it cannot be saved: the setting still applies until the app quits. Its voice options are kept.
  Future<void> setSpeech(bool on) async {
    if (on == _speech) return;
    _speech = on;
    await _changed();
  }

  /// Changes the voice, the speed or the volume of the built-in speech, as [setSpeech] does.
  Future<void> setVoiceOptions(VoiceOptions options) async {
    if (options == _voiceOptions) return;
    _voiceOptions = options;
    await _changed();
  }

  /// Tells the screens, then writes every setting: a save never loses the others. Written in one go
  /// (synchronously): two quick changes never mix in the file, and the last one stays.
  Future<void> _changed() async {
    notifyListeners();
    final file = this.file;
    if (file == null) return;
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      jsonEncode({
        'speech': _speech,
        'voice': ?_voiceOptions.voice,
        'speed': _voiceOptions.speed.name,
        'volume': _voiceOptions.volume,
      }),
    );
  }

  /// [speech] as a listenable, for [BuiltInSpeech].
  late final ValueListenable<bool> speechOn = _SpeechOn(this);
}

class _SpeechOn extends ValueListenable<bool> {
  _SpeechOn(this._settings);

  final DeviceSettings _settings;

  @override
  bool get value => _settings.speech;

  @override
  void addListener(VoidCallback listener) => _settings.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _settings.removeListener(listener);
}

/// Gives the screens the [DeviceSettings] of the app, and rebuilds them when one changes.
class DeviceSettingsScope extends InheritedNotifier<DeviceSettings> {
  const DeviceSettingsScope({
    super.key,
    required DeviceSettings settings,
    required super.child,
  }) : super(notifier: settings);

  static DeviceSettings of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DeviceSettingsScope>()!
      .notifier!;
}
