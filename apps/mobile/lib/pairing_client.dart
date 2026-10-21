import 'dart:convert';

import 'package:http/http.dart' as http;

import 'discovery.dart';

/// Why a call to the daemon failed. The screen maps each value to a message.
enum PairingFailure {
  /// `POST /pair` answered 401 or 403: wrong, expired or already used code.
  codeRefused,

  /// An authenticated call answered 401: the token was revoked or is unknown.
  tokenRejected,

  /// Network failure, timeout, or an answer that does not follow ADR 0004.
  unavailable,
}

class PairingException implements Exception {
  PairingException(this.failure);

  final PairingFailure failure;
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
