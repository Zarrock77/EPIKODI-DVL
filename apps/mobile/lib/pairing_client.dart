import 'dart:convert';

import 'package:http/http.dart' as http;

import 'discovery.dart';

/// Why a call to the daemon failed. The screen maps each value to a message.
enum PairingFailure {
  /// `POST /pair` answered 401 or 403: wrong, expired or already used code.
  codeRefused,

  /// `POST /pair` answered 429: too many wrong codes, pairing is blocked for a few minutes.
  blocked,

  /// An authenticated call answered 401: the token was revoked or is unknown.
  tokenRejected,

  /// A player call answered 409: no desktop app is registered as the player.
  noPlayer,

  /// Network failure, timeout, or an answer that does not follow ADR 0004.
  unavailable,
}

class PairingException implements Exception {
  PairingException(this.failure, {this.retryAfter});

  final PairingFailure failure;

  /// Only set for [PairingFailure.blocked], when the daemon sent `Retry-After`.
  final Duration? retryAfter;
}

/// A media source listed by `GET /sources` (the daemon never returns its password).
class Source {
  const Source({required this.id, required this.url});

  final String id;
  final String url;
}

/// Pairing and authenticated calls of ADR 0004. Tests replace it with a fake.
abstract class PairingClient {
  /// `POST /pair`: returns the device token, or throws [PairingException].
  Future<String> pair(DaemonEndpoint daemon, String code, String deviceName);

  /// `GET /sources` with the device token, or throws [PairingException].
  Future<List<Source>> sources(DaemonEndpoint daemon, String token);

  /// `POST /player/resume` or `/player/pause`, or throws [PairingException].
  Future<void> setPlaying(DaemonEndpoint daemon, String token, bool playing);

  /// `GET /player`: whether the player is playing, null when none is connected.
  Future<bool?> isPlaying(DaemonEndpoint daemon, String token);
}

class HttpPairingClient implements PairingClient {
  HttpPairingClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<String> pair(
    DaemonEndpoint daemon,
    String code,
    String deviceName,
  ) async {
    final response = await _send(
      () => _client.post(
        daemon.baseUrl.resolve('/pair'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'code': code, 'device_name': deviceName}),
      ),
    );
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw PairingException(PairingFailure.codeRefused);
    }
    if (response.statusCode == 429) {
      // shortcut: only the delay-seconds form of Retry-After, not the HTTP-date form.
      final seconds = int.tryParse(response.headers['retry-after'] ?? '');
      throw PairingException(
        PairingFailure.blocked,
        retryAfter: seconds == null || seconds <= 0
            ? null
            : Duration(seconds: seconds),
      );
    }
    return _parse(response, (body) => body['token'] as String);
  }

  @override
  Future<List<Source>> sources(DaemonEndpoint daemon, String token) async {
    final response = await _send(
      () => _client.get(
        daemon.baseUrl.resolve('/sources'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    if (response.statusCode == 401) {
      throw PairingException(PairingFailure.tokenRejected);
    }
    return _parse(
      response,
      (body) => [
        for (final item in body as List<dynamic>)
          Source(id: item['id'] as String, url: item['url'] as String),
      ],
    );
  }

  @override
  Future<void> setPlaying(
    DaemonEndpoint daemon,
    String token,
    bool playing,
  ) async {
    final response = await _send(
      () => _client.post(
        daemon.baseUrl.resolve(playing ? '/player/resume' : '/player/pause'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    _checkPlayer(response);
  }

  @override
  Future<bool?> isPlaying(DaemonEndpoint daemon, String token) async {
    final response = await _send(
      () => _client.get(
        daemon.baseUrl.resolve('/player'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    _checkPlayer(response);
    return _parse(
      response,
      (body) => body['connected'] == true
          ? (body['state']?['playing'] as bool?)
          : null,
    );
  }

  void _checkPlayer(http.Response response) {
    if (response.statusCode == 401) {
      throw PairingException(PairingFailure.tokenRejected);
    }
    if (response.statusCode == 409) {
      throw PairingException(PairingFailure.noPlayer);
    }
  }

  /// Parses a 2xx JSON body; anything else is outside ADR 0004.
  T _parse<T>(http.Response response, T Function(dynamic body) read) {
    try {
      if (response.statusCode ~/ 100 != 2) throw const FormatException();
      return read(jsonDecode(response.body));
    } on Object {
      throw PairingException(PairingFailure.unavailable);
    }
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(const Duration(seconds: 5));
    } on Object {
      throw PairingException(PairingFailure.unavailable);
    }
  }
}
