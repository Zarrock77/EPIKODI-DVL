import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:api_client/export.dart' as api;
import 'package:flutter/widgets.dart';

import 'app_error.dart';
import 'daemon_session.dart';

/// Opens the event socket; tests give a fake one.
typedef OpenSocket = Future<WebSocket> Function(
  Uri url,
  Map<String, dynamic> headers,
);

Future<WebSocket> _openSocket(Uri url, Map<String, dynamic> headers) =>
    WebSocket.connect(url.toString(), headers: headers);

/// Whether what [PlayerState] says is live.
enum LinkState { connected, reconnecting }

/// The player on the TV, as the daemon last told it. While [link] is
/// [LinkState.reconnecting], the other fields are the last ones known.
@immutable
class PlayerState {
  const PlayerState({
    this.link = LinkState.reconnecting,
    this.playerConnected = false,
    this.playback,
    this.volume,
  });

  final LinkState link;

  /// Whether the desktop app is registered as the player.
  final bool playerConnected;

  /// What plays, with its position and tracks; null when nothing plays.
  final api.Playback? playback;

  /// Null until the player reports one.
  final api.Volume? volume;
}

/// Follows `/ws/events` (docs/daemon/events.md) and reconnects by itself, between [start] and
/// [stop]. The connection is closed while the app is in the background.
///
/// shortcut: it retries the address of the session only; when a daemon that changed its address
/// during an outage has to be followed, look for its id again (`findLastDaemon`).
class PlayerLink extends ValueNotifier<PlayerState> {
  PlayerLink(
    this._session,
    this._token, {
    OpenSocket? openSocket,
    this.firstDelay = const Duration(milliseconds: 500),
    this.maxDelay = const Duration(seconds: 5),
    this.pingInterval = const Duration(seconds: 5),
    this.connectTimeout = const Duration(seconds: 5),
  }) : _open = openSocket ?? _openSocket,
       _delay = firstDelay,
       super(const PlayerState());

  final DaemonSession _session;
  final String _token;
  final OpenSocket _open;

  /// Wait before the first retry; it doubles up to [maxDelay], until a snapshot arrives.
  final Duration firstDelay;
  final Duration maxDelay;

  /// A lost Wi-Fi closes nothing by itself: a ping without answer in this time closes the socket.
  final Duration pingInterval;
  final Duration connectTimeout;

  Duration _delay;
  AppLifecycleListener? _lifecycle;
  WebSocket? _socket;
  Timer? _retryTimer;

  /// Number of the current connection: what an older one still says is dropped.
  int _attempt = 0;

  int _seq = 0;
  bool _playerConnected = false;

  /// Kept as received, so a field the generated model learns later is not lost here.
  Map<String, Object?>? _playback;
  api.Volume? _volume;

  void start() {
    if (_lifecycle != null) return;
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _close();
        _publish(LinkState.reconnecting);
      },
      onShow: _reconnectNow,
      // The notification shade (Wi-Fi switch) does not hide the app: do not wait there either.
      onResume: () {
        if (_retryTimer?.isActive ?? false) _reconnectNow();
      },
    );
    unawaited(_connect());
  }

  /// Closes the connection. Does not notify: it is called while the widget tree is torn down.
  void stop() {
    _lifecycle?.dispose();
    _lifecycle = null;
    _close();
  }

  void _close() {
    _attempt++;
    _retryTimer?.cancel();
    _socket?.close().ignore();
    _socket = null;
  }

  void _reconnectNow() {
    _delay = firstDelay;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    _close();
    if (_session.unpaired.value) return;
    final attempt = _attempt;
    final WebSocket socket;
    try {
      final opening = _open(
        _session.endpoint.baseUrl.replace(scheme: 'ws', path: '/ws/events'),
        {'Authorization': 'Bearer $_token'},
      );
      socket = await opening.timeout(
        connectTimeout,
        onTimeout: () {
          opening.then((late) => late.close()).ignore();
          throw TimeoutException('no answer');
        },
      );
    } on WebSocketException {
      // A refused handshake does not say why: a REST call does, and sets `unpaired` on a 401.
      try {
        await _session.call((rest) => rest.player.playerStatus());
      } on AppError {
        // Nothing more to do than retrying.
      }
      return _retry(attempt);
    } on Object {
      return _retry(attempt);
    }
    if (attempt != _attempt) {
      socket.close().ignore();
      return;
    }
    socket.pingInterval = pingInterval;
    _socket = socket;
    socket.listen(
      (message) {
        if (attempt == _attempt) _onMessage(message);
      },
      onError: (_) {}, // onDone follows
      onDone: () => _onDone(attempt, socket.closeCode),
    );
  }

  void _onDone(int attempt, int? closeCode) {
    if (attempt != _attempt) return;
    if (closeCode == WebSocketStatus.policyViolation) {
      _close();
      _session.unpaired.value = true; // removed on the TV
    } else if (closeCode == 1013) {
      _publish(LinkState.reconnecting);
      unawaited(_connect()); // the daemon dropped a slow client: come back
    } else {
      _retry(attempt);
    }
  }

  void _retry(int attempt) {
    if (attempt != _attempt || _session.unpaired.value) return;
    _close();
    _publish(LinkState.reconnecting);
    _retryTimer = Timer(_delay, () => unawaited(_connect()));
    _delay = _delay * 2 > maxDelay ? maxDelay : _delay * 2;
  }

  void _onMessage(Object? message) {
    try {
      final data = jsonDecode(message as String) as Map<String, Object?>;
      final type = data.remove('type') as String;
      final seq = data.remove('seq') as int;
      if (type != 'snapshot' && seq != _seq + 1) {
        _publish(LinkState.reconnecting);
        unawaited(_connect()); // an event was missed: a new snapshot has it
        return;
      }
      _seq = seq;
      switch (type) {
        case 'snapshot':
          _playerConnected = data['player_connected'] as bool;
          _playback = data['playback'] as Map<String, Object?>?;
          final volume = data['volume'] as Map<String, Object?>?;
          _volume = volume == null ? null : api.Volume.fromJson(volume);
        case 'player.connected':
          _playerConnected = true;
        case 'player.disconnected':
          _playerConnected = false;
        case 'playback.started':
          _playback = {...data, 'position_ms': 0, 'playing': true};
        case 'playback.paused' || 'playback.resumed':
          _playback = {
            ...?_playback,
            ...data,
            'playing': type == 'playback.resumed',
          };
        case 'playback.position':
          // Without a playback: an older player, which only reports positions.
          _playback = {
            ..._playback ?? {'playing': true},
            ...data,
          };
        case 'playback.tracks':
          if (_playback case final playback?) {
            _playback = {...playback, 'tracks': data};
          }
        case 'playback.stopped':
          _playback = null;
        case 'volume':
          _volume = api.Volume.fromJson(data);
        default:
          return;
      }
      _publish(LinkState.connected);
      if (type == 'snapshot') _delay = firstDelay;
    } on Object {
      _playback =
          null; // it may be what cannot be read, and [_retry] publishes it
      _retry(_attempt); // not the protocol we know: start again from a snapshot
    }
  }

  void _publish(LinkState link) {
    final playback = _playback;
    value = PlayerState(
      link: link,
      playerConnected: _playerConnected,
      playback: playback == null ? null : api.Playback.fromJson(playback),
      volume: _volume,
    );
  }
}
