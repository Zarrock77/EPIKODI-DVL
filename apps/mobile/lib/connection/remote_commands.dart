import 'dart:async';
import 'dart:collection';

import 'package:api_client/export.dart' as api;
import 'package:flutter/foundation.dart';

import 'app_error.dart';
import 'daemon_session.dart';

/// One press: a call on the generated client.
typedef RemoteCall = Future<Object?> Function(api.RestClient rest);

/// Sends the presses of the remote one at a time, so the TV gets them in the order they were made.
/// A press that cannot leave soon is dropped: it must not act on the TV long after.
class RemoteCommands {
  RemoteCommands(this._session);

  /// How long a press may wait for the previous one before it is dropped.
  static const maxWait = Duration(seconds: 1);

  final DaemonSession _session;

  /// The failure of the last press sent, null once one succeeds.
  final error = ValueNotifier<AppError?>(null);

  final _waiting = Queue<({RemoteCall call, Timer expiry})>();
  bool _sending = false;
  bool _disposed = false;

  /// True while a press waits for its answer; a held key skips its turn then.
  bool get busy => _sending;

  void send(RemoteCall call) {
    late final ({RemoteCall call, Timer expiry}) press;
    press = (call: call, expiry: Timer(maxWait, () => _waiting.remove(press)));
    _waiting.add(press);
    if (!_sending) _drain();
  }

  Future<void> _drain() async {
    _sending = true;
    while (_waiting.isNotEmpty) {
      final press = _waiting.removeFirst();
      press.expiry.cancel();
      AppError? failure;
      try {
        await _session.call(press.call);
      } on AppError catch (caught) {
        failure = caught;
        _drop(); // made while this one was failing: too old to send
      }
      if (_disposed) break;
      error.value = failure;
    }
    _sending = false;
  }

  void _drop() {
    for (final press in _waiting) {
      press.expiry.cancel();
    }
    _waiting.clear();
  }

  void dispose() {
    _disposed = true;
    _drop();
    error.dispose();
  }
}
