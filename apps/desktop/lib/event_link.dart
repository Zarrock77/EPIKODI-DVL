import 'dart:async';

import 'daemon_channel.dart';

/// Something the daemon says has changed; the app reads it again.
enum DaemonChange {
  /// An extension was installed or removed, started, stopped or failed: `GET /extensions`.
  extensions,

  /// A card of an extension appeared, changed or went: `GET /widgets`.
  widgets,
}

/// The events of the daemon (`/ws/events`, protocol in docs/daemon/events.md), once for the whole app. It
/// only tells what to read again, never the new state: an event that was missed is then made up for by
/// the same reading.
class EventLink {
  EventLink(
    String baseUrl, {
    String? token,
    Duration retryDelay = const Duration(seconds: 2),
  }) {
    _channel = DaemonChannel(
      baseUrl,
      '/ws/events',
      token: token,
      retryDelay: retryDelay,
      onMessage: _handle,
    );
  }

  late final DaemonChannel _channel;
  final _changes = StreamController<DaemonChange>.broadcast();

  /// The number of the last event received.
  int? _seq;

  /// The local token, as [DaemonChannel.token].
  set token(String? token) => _channel.token = token;

  /// What changed. Everything did after a connection and when an event was missed.
  Stream<DaemonChange> get changes => _changes.stream;

  /// Connects, and keeps reconnecting until [close].
  void start() => _channel.start();

  void _handle(Map<dynamic, dynamic> event) {
    final seq = event['seq'];
    if (seq is! int) return;
    // The snapshot opens every connection. Its number tells nothing: a daemon started again counts from
    // zero, so it may be the one we wait for.
    final missed = event['type'] == 'snapshot' || seq != (_seq ?? 0) + 1;
    _seq = seq;
    if (missed) {
      DaemonChange.values.forEach(_changes.add);
    } else if (event['type'] == 'extension.changed') {
      _changes.add(DaemonChange.extensions);
    } else if (event['type'] == 'widget.changed') {
      _changes.add(DaemonChange.widgets);
    }
  }

  /// Closes the connection for good.
  Future<void> close() async {
    await _channel.close();
    await _changes.close();
  }
}
