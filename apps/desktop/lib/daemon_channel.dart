import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A WebSocket channel of the daemon, connected with the local token and connected again until [close].
class DaemonChannel {
  DaemonChannel(
    String baseUrl,
    String path, {
    required this.onMessage,
    this.onConnected,
    this.token,
    this.retryDelay = const Duration(seconds: 2),
  }) {
    final base = Uri.parse(baseUrl);
    _url = base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: path,
    );
  }

  /// Called with each message; one that is not a JSON object is ignored.
  final void Function(Map<dynamic, dynamic> message) onMessage;

  /// Called after each connection: the daemon knows nothing of us yet.
  final void Function()? onConnected;

  /// Local token sent in the handshake; the daemon refuses the connection without it. Read at each
  /// connection, so a new token set here is used from the next reconnection.
  String? token;
  final Duration retryDelay;
  late final Uri _url;
  WebSocket? _socket;
  bool _closed = false;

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
        onConnected?.call();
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
    if (data is Map) onMessage(data);
  }

  /// Dropped while disconnected: [onConnected] catches up after the next connection.
  void send(Map<String, Object?> message) => _socket?.add(jsonEncode(message));

  /// Closes the connection for good.
  Future<void> close() async {
    _closed = true;
    // Nothing may be added to a socket we closed (dart:io throws), so it is forgotten first.
    final socket = _socket;
    _socket = null;
    await socket?.close();
  }
}
