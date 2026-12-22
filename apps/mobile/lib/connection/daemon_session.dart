import 'package:api_client/export.dart' as api;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'app_error.dart';
import 'discovery.dart';
import 'player_link.dart';
import 'token_store.dart';

/// A [Dio] for [endpoint]: base URL, 5 s timeouts and, once paired, the device token.
/// [adapter] lets tests answer without a network.
Dio daemonDio(
  DaemonEndpoint endpoint, {
  String? token,
  HttpClientAdapter? adapter,
}) {
  const timeout = Duration(seconds: 5);
  final dio = Dio(
    BaseOptions(
      baseUrl: endpoint.baseUrl.toString(),
      connectTimeout: timeout,
      sendTimeout: timeout,
      receiveTimeout: timeout,
      headers: {if (token != null) 'Authorization': 'Bearer $token'},
    ),
  );
  if (adapter != null) dio.httpClientAdapter = adapter;
  return dio;
}

/// One paired daemon: its endpoint and the generated client, authenticated with the device token.
/// Every screen after pairing calls the daemon through [call].
class DaemonSession {
  DaemonSession(
    this.endpoint,
    String token, {
    HttpClientAdapter? httpAdapter,
    OpenSocket? openSocket,
  }) : _headers = {'Authorization': 'Bearer $token'},
       _rest = api.RestClient(
         daemonDio(endpoint, token: token, adapter: httpAdapter),
       ) {
    player = PlayerLink(this, token, openSocket: openSocket);
  }

  final DaemonEndpoint endpoint;
  final api.RestClient _rest;
  final Map<String, String> _headers;

  /// An image of the daemon ([path] as it gives it, e.g. `/images/7?size=thumb`), read with the
  /// token. Only the path and the query are used: the token never goes to another host.
  ImageProvider image(String path) {
    final asked = Uri.parse(path);
    return NetworkImage(
      endpoint.baseUrl
          .replace(path: asked.path, query: asked.hasQuery ? asked.query : null)
          .toString(),
      headers: _headers,
    );
  }

  /// The live state of the player; the remote shell starts and stops it.
  late final PlayerLink player;

  /// Becomes true when the daemon refuses the token; the shell then goes back to pairing.
  final unpaired = ValueNotifier<bool>(false);

  /// Runs [request] on the generated client; any failure is thrown as an [AppError].
  Future<T> call<T>(Future<T> Function(api.RestClient rest) request) async {
    try {
      return await request(_rest);
    } on Object catch (error) {
      final appError = AppError.from(error);
      if (appError.kind == AppErrorKind.unauthorized) unpaired.value = true;
      throw appError;
    }
  }
}

/// Opens sessions: pairs with a daemon, or reuses the token stored for it.
class DaemonConnector {
  DaemonConnector({required this.store, this.httpAdapter, this.openSocket});

  final TokenStore store;

  /// Null in the app; tests give a fake one, so no screen needs a network.
  final HttpClientAdapter? httpAdapter;
  final OpenSocket? openSocket;

  /// The session of a daemon this phone already paired with at this address, null otherwise.
  /// Calls nothing.
  Future<DaemonSession?> stored(DaemonEndpoint endpoint) async {
    final token = await store.read(endpoint);
    return token == null ? null : _session(endpoint, token);
  }

  DaemonSession _session(DaemonEndpoint endpoint, String token) =>
      DaemonSession(
        endpoint,
        token,
        httpAdapter: httpAdapter,
        openSocket: openSocket,
      );

  /// The address this phone paired the id of [endpoint] at, when it is not [endpoint]'s: the
  /// daemon moved, or another device claims its id. Null otherwise. Calls nothing.
  Future<String?> pairedElsewhere(DaemonEndpoint endpoint) async {
    final address = await store.pairedAddress(endpoint);
    return address == endpoint.baseUrl.authority ? null : address;
  }

  /// The user checked on the TV that [endpoint] is the daemon paired elsewhere: its token may go
  /// there from now on.
  Future<DaemonSession?> confirmAddress(DaemonEndpoint endpoint) async {
    await store.confirmAddress(endpoint);
    return stored(endpoint);
  }

  /// `POST /pair`, then stores the token. Throws an [AppError], [AppErrorKind.codeRefused] when
  /// the daemon refuses the code.
  Future<DaemonSession> pair(
    DaemonEndpoint endpoint,
    String code,
    String deviceName,
  ) async {
    final rest = api.RestClient(daemonDio(endpoint, adapter: httpAdapter));
    final String token;
    try {
      final paired = await rest.pairing.pair(
        body: api.PairRequest(code: code, deviceName: deviceName),
      );
      token = paired.token;
    } on Object catch (error) {
      final appError = AppError.from(error);
      // On /pair, 401 and 403 are about the code: there is no token yet.
      throw appError.code == 'unauthorized' || appError.code == 'forbidden'
          ? AppError(AppErrorKind.codeRefused, code: appError.code)
          : appError;
    }
    // Learn the id of a typed or scanned address, so the token follows the daemon if its IP changes.
    final known = endpoint.id == null
        ? endpoint.withId(await _idOrNull(endpoint))
        : endpoint;
    await store.write(known, token);
    return _session(known, token);
  }

  /// `GET /health` (open route): the daemon id at [endpoint], null when it gives none. Throws when
  /// the daemon does not answer.
  Future<String?> daemonId(DaemonEndpoint endpoint) async =>
      (await api.RestClient(
        daemonDio(endpoint, adapter: httpAdapter),
      ).health.health()).daemonId;

  /// [daemonId], null when the daemon does not answer: the id is a bonus, never a reason to fail.
  Future<String?> _idOrNull(DaemonEndpoint endpoint) async {
    try {
      return await daemonId(endpoint);
    } on Object {
      return null;
    }
  }

  /// Drops the token of [endpoint]: the daemon refused it, or the user forgot this daemon.
  Future<void> forget(DaemonEndpoint endpoint) => store.delete(endpoint);
}
