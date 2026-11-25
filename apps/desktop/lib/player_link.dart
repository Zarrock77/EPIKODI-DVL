import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A "play" command sent by the daemon to the registered player.
class PlayCommand {
  const PlayCommand({required this.url, required this.title});

  final String url;
  final String title;
}

/// The channel on which this app registers as the player (`/ws/player`, protocol in docs/daemon/player-channel.md).
/// It reconnects by itself, so the daemon may start after the app or restart.
class PlayerLink {
  PlayerLink(
    String baseUrl, {
    this.token,
    this.retryDelay = const Duration(seconds: 2),
  }) {
    final base = Uri.parse(baseUrl);
    _url = base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '/ws/player',
    );
  }

  /// Local token sent in the handshake; the daemon refuses the registration without it. Read at
  /// each connection, so a new token set here is used from the next reconnection.
  String? token;
  final Duration retryDelay;
  late final Uri _url;
  final _commands = StreamController<PlayCommand>.broadcast();
  final _pauses = StreamController<bool>.broadcast();
  WebSocket? _socket;
  bool _closed = false;
  int? _lastSecond;
  bool? _lastPlaying;

  Stream<PlayCommand> get commands => _commands.stream;

  /// `pause` (true) and `resume` (false) commands, for the video that is playing.
  Stream<bool> get pauses => _pauses.stream;

  /// Connects, and keeps reconnecting until [close].
  void start() => unawaited(_run());

  Future<void> _run() async {
    while (!_closed) {
      try {
        final token = this.token;
        final socket = await WebSocket.connect(
          _url.toString(),
          headers: token == null ? null : {'Authorization': 'Bearer $token'},
        );
        _socket = socket;
        _lastSecond = _lastPlaying =
            null; // the daemon knows nothing of us yet: report again
        await for (final message in socket) {
          _handle(message);
        }
      } on Exception {
        // The daemon is not reachable (yet) or the connection broke: retry below.
      }
      _socket = null;
      if (!_closed) await Future<void>.delayed(retryDelay);
    }
  }

  void _handle(dynamic message) {
    if (message is! String) return;
    final Object? data;
    try {
      data = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (data is Map &&
        data['type'] == 'play' &&
        data['url'] is String &&
        data['title'] is String) {
      _commands.add(
        PlayCommand(url: data['url'] as String, title: data['title'] as String),
      );
    } else if (data is Map &&
        (data['type'] == 'pause' || data['type'] == 'resume')) {
      _pauses.add(data['type'] == 'pause');
    }
  }

  /// Tells the daemon where the player is. Sent when the second or the playing state changes,
  /// not on every tick of the player. Dropped while disconnected.
  void report(Duration position, Duration duration, bool playing) {
    final socket = _socket;
    if (socket == null ||
        (position.inSeconds == _lastSecond && playing == _lastPlaying)) {
      return;
    }
    _lastSecond = position.inSeconds;
    _lastPlaying = playing;
    socket.add(
      jsonEncode({
        'type': 'position',
        'position_ms': position.inMilliseconds,
        'duration_ms': duration.inMilliseconds,
        'playing': playing,
      }),
    );
  }

  Future<void> close() async {
    _closed = true;
    await _socket?.close();
    await _commands.close();
    await _pauses.close();
  }
}
