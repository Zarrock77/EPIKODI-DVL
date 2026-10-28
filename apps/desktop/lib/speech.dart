import 'dart:io';

import 'package:flutter/foundation.dart';

/// Reads a text aloud.
typedef Speak = Future<void> Function(String text);

/// Built-in speech synthesis for Linux, for a person with no screen reader: speech-dispatcher's `spd-say`.
/// Do not run it together with Orca, both would speak.
// shortcut: needs the speech-dispatcher package on the system and starts one process per sentence;
// replace it by a binding if the fallback is kept.
Future<void> speakWithSpeechDispatcher(String text) async {
  try {
    await Process.run('spd-say', [
      '--cancel',
    ]); // the previous item is cut, as the focus moved on
    await Process.run('spd-say', ['--', text]);
  } on ProcessException catch (e) {
    debugPrint('Speech synthesis unavailable: ${e.message}');
  }
}
