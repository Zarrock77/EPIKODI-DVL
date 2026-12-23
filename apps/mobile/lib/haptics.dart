import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The vibration felt on a press of the remote, and the "Vibration" setting that turns it off.
class Haptics {
  Haptics({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _key = 'haptics';

  final enabled = ValueNotifier<bool>(true);

  Future<void> load() async {
    try {
      enabled.value = await _storage.read(key: _key) != 'off';
    } on Exception catch (error) {
      // Not worth stopping the app: the default stays.
      debugPrint('Vibration setting not read: $error');
    }
  }

  Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      await _storage.write(key: _key, value: value ? 'on' : 'off');
    } on Exception catch (error) {
      // The choice still applies until the app is closed.
      debugPrint('Vibration setting not saved: $error');
    }
  }

  /// One light impact, none when the setting is off. Android also drops it when touch vibration
  /// is turned off for all apps.
  void press() {
    if (enabled.value) HapticFeedback.lightImpact();
  }
}

final haptics = Haptics();
