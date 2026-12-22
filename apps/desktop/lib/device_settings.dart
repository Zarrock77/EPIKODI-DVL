import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'speech.dart';
import 'theme.dart';

/// The settings of this device, not of a profile: they are needed before a profile is chosen, and
/// even before the daemon answers (its error screen is read out too). Kept in a small JSON file of
/// the user's configuration folder, never on the daemon (see `docs/desktop/settings.md`).
///
/// [speech]: the built-in speech synthesis ([BuiltInSpeech]), off by default; [voiceOptions]: its
/// voice, speed and volume. [reduceAnimations]: no movement in the interface ([ReduceAnimations]),
/// off by default.
class DeviceSettings extends ChangeNotifier {
  /// Settings kept in memory only, unless [file] is given.
  DeviceSettings({
    this._speech = false,
    this._voiceOptions = const VoiceOptions(),
    this._reduceAnimations = false,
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
        reduceAnimations: json['reduceAnimations'] == true,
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
  void setSpeech(bool on) {
    if (on == _speech) return;
    _speech = on;
    _changed();
  }

  /// Changes the voice, the speed or the volume of the built-in speech, as [setSpeech] does.
  void setVoiceOptions(VoiceOptions options) {
    if (options == _voiceOptions) return;
    _voiceOptions = options;
    _changed();
  }

  bool _reduceAnimations;
  bool get reduceAnimations => _reduceAnimations;

  /// Stops or allows the animations at once, then saves it, as [setSpeech] does.
  void setReduceAnimations(bool on) {
    if (on == _reduceAnimations) return;
    _reduceAnimations = on;
    _changed();
  }

  /// Applies a change, then writes every setting: the file is replaced whole. Written in one go, so two
  /// quick changes never mix in it.
  // shortcut: the write holds the interface and is not atomic: fine for a file this small, but a crash
  // in the middle of it loses the settings ([load] then gives the defaults). If the file grows, write a
  // temporary file and rename it.
  void _changed() {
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
        'reduceAnimations': _reduceAnimations,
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

/// Turns [MediaQuery.disableAnimationsOf] on below it when « Reduce animations » is on, or when the
/// system asks for it: the whole app reads that one value ([DvlMotion.of]). The theme follows it too
/// ([DvlTheme.stillData]), for the page changes and the Material widgets that do not read it, and the
/// scroll bars are left out: they only fade in and out.
class ReduceAnimations extends StatelessWidget {
  const ReduceAnimations({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final theme = DvlTheme.of(context);
    final still =
        media.disableAnimations ||
        DeviceSettingsScope.of(context).reduceAnimations;
    return MediaQuery(
      data: media.copyWith(disableAnimations: still),
      child: Theme(
        data: still ? theme.stillData : theme.data,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context)
              .copyWith(scrollbars: !still),
          child: child,
        ),
      ),
    );
  }
}
