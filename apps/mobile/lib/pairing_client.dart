import 'package:api_client/export.dart' as api;
import 'package:api_client/export.dart' show SourceOut;
import 'package:dio/dio.dart';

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

/// Pairing and authenticated calls of ADR 0004. Tests replace it with a fake.
abstract class PairingClient {
  /// `POST /pair`: returns the device token, or throws [PairingException].
  Future<String> pair(DaemonEndpoint daemon, String code, String deviceName);

  /// `GET /sources` with the device token, or throws [PairingException].
  Future<List<SourceOut>> sources(DaemonEndpoint daemon, String token);

  /// `POST /player/resume` or `/player/pause`, or throws [PairingException].
  Future<void> setPlaying(DaemonEndpoint daemon, String token, bool playing);

  /// `GET /player`: whether the player is playing, null when none is connected.
  Future<bool?> isPlaying(DaemonEndpoint daemon, String token);
}

class HttpPairingClient implements PairingClient {
  /// [adapter] lets tests answer without a network.
  HttpPairingClient({this._adapter});

  final HttpClientAdapter? _adapter;

  @override
  Future<String> pair(DaemonEndpoint daemon, String code, String deviceName) =>
      _call(
        daemon,
        null,
        {401: PairingFailure.codeRefused, 403: PairingFailure.codeRefused},
        (rest) async => (await rest.pairing.pair(
          body: api.PairRequest(code: code, deviceName: deviceName),
        )).token,
      );

  @override
  Future<List<SourceOut>> sources(DaemonEndpoint daemon, String token) => _call(
    daemon,
    token,
    {401: PairingFailure.tokenRejected},
    (rest) => rest.sources.listSources(),
  );

  @override
  Future<void> setPlaying(DaemonEndpoint daemon, String token, bool playing) =>
      _call(
        daemon,
        token,
        _playerFailures,
        (rest) => playing ? rest.player.resume() : rest.player.pause(),
      );

  @override
  Future<bool?> isPlaying(DaemonEndpoint daemon, String token) =>
      _call(daemon, token, _playerFailures, (rest) async {
        final status = await rest.player.playerStatus();
        return status.connected ? status.state?.playing : null;
      });

  static const _playerFailures = {
    401: PairingFailure.tokenRejected,
    409: PairingFailure.noPlayer,
  };

  /// Runs [request] on a generated client; [failures] maps a status to its failure, any other
  /// error (network, timeout, status, body outside ADR 0004) is [PairingFailure.unavailable].
  Future<T> _call<T>(
    DaemonEndpoint daemon,
    String? token,
    Map<int, PairingFailure> failures,
    Future<T> Function(api.RestClient rest) request,
  ) async {
    const timeout = Duration(seconds: 5);
    final dio = Dio(
      BaseOptions(
        baseUrl: daemon.baseUrl.toString(),
        connectTimeout: timeout,
        sendTimeout: timeout,
        receiveTimeout: timeout,
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      ),
    );
    if (_adapter != null) dio.httpClientAdapter = _adapter;
    try {
      return await request(api.RestClient(dio));
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 429 && token == null) {
        // shortcut: only the delay-seconds form of Retry-After, not the HTTP-date form.
        final seconds = int.tryParse(
          e.response?.headers.value('retry-after') ?? '',
        );
        throw PairingException(
          PairingFailure.blocked,
          retryAfter: seconds == null || seconds <= 0
              ? null
              : Duration(seconds: seconds),
        );
      }
      throw PairingException(failures[status] ?? PairingFailure.unavailable);
    } on Object {
      throw PairingException(PairingFailure.unavailable);
    }
  }
}
