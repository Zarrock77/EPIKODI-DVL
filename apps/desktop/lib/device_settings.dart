import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The settings of this device, not of a profile: they are needed before a profile is chosen, and
/// even before the daemon answers (its error screen is read out too). Kept in a small JSON file of
/// the user's configuration folder, never on the daemon (see `docs/desktop/settings.md`).
///
/// [speech]: the built-in speech synthesis ([BuiltInSpeech]), off by default.
class DeviceSettings extends ChangeNotifier {
  /// Settings kept in memory only, unless [file] is given.
  DeviceSettings({this._speech = false, this.file});

  /// Reads [file]. A missing or unreadable file gives the defaults: the app always starts.
  static Future<DeviceSettings> load(File file) async {
    try {
      final json = jsonDecode(await file.readAsString());
      return DeviceSettings(
        speech: json is Map && json['speech'] == true,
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

  /// Turns the built-in speech on or off at once, then saves it. Throws a [FileSystemException] when
  /// it cannot be saved: the setting still applies until the app quits.
  Future<void> setSpeech(bool on) async {
    if (on == _speech) return;
    _speech = on;
    notifyListeners();
    final file = this.file;
    if (file == null) return;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode({'speech': on}));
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
