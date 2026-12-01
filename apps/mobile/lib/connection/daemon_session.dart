import 'package:api_client/export.dart' as api;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'app_error.dart';
import 'discovery.dart';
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
  DaemonSession(this.endpoint, String token, {HttpClientAdapter? httpAdapter})
    : _rest = api.RestClient(
        daemonDio(endpoint, token: token, adapter: httpAdapter),
      );

  final DaemonEndpoint endpoint;
  final api.RestClient _rest;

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
  DaemonConnector({required this.store, this.httpAdapter});

  final TokenStore store;

  /// Null in the app; tests give a fake one, so no screen needs a network.
  final HttpClientAdapter? httpAdapter;

  /// The session of a daemon this phone already paired with, null otherwise. Calls nothing.
  Future<DaemonSession?> stored(DaemonEndpoint endpoint) async {
    final token = await store.read(endpoint);
    return token == null
        ? null
        : DaemonSession(endpoint, token, httpAdapter: httpAdapter);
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
    await store.write(endpoint, token);
    return DaemonSession(endpoint, token, httpAdapter: httpAdapter);
  }

  /// `GET /health` (open route): the daemon id at [endpoint], null when it gives none. Throws when
  /// the daemon does not answer.
  Future<String?> daemonId(DaemonEndpoint endpoint) async {
    await api.RestClient(daemonDio(endpoint, adapter: httpAdapter)).health
        .health();
    // shortcut: the generated `Health` has no id until #357 adds it; then return it here.
    return null;
  }

  /// Drops the token of [endpoint]: the daemon refused it, or the user forgot this daemon.
  Future<void> forget(DaemonEndpoint endpoint) => store.delete(endpoint);
}
