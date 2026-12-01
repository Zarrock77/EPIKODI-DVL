import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:salon_mobile/connection/daemon_session.dart';
import 'package:salon_mobile/connection/discovery.dart';
import 'package:salon_mobile/connection/token_store.dart';
import 'package:salon_mobile/theme/dvl_theme.dart';

const salon = DaemonEndpoint(
  name: 'Living room',
  host: '192.168.1.10',
  port: 8000,
);

class FakeDiscovery implements DaemonDiscovery {
  final streams = <StreamController<List<DaemonEndpoint>>>[];

  StreamController<List<DaemonEndpoint>> get current => streams.last;

  @override
  Stream<List<DaemonEndpoint>> daemons() {
    final controller = StreamController<List<DaemonEndpoint>>();
    streams.add(controller);
    return controller.stream;
  }
}

class FakeStore implements TokenStore {
  FakeStore([String? token]) {
    if (token != null) tokens[salon.baseUrl.authority] = token;
  }

  final tokens = <String, String>{};

  @override
  Future<String?> read(DaemonEndpoint daemon) async =>
      tokens[daemon.baseUrl.authority];

  @override
  Future<void> write(DaemonEndpoint daemon, String token) async =>
      tokens[daemon.baseUrl.authority] = token;

  @override
  Future<void> delete(DaemonEndpoint daemon) async =>
      tokens.remove(daemon.baseUrl.authority);
}

/// A JSON answer of the daemon.
ResponseBody reply(
  Object? json, {
  int status = 200,
  Map<String, String> headers = const {},
}) => ResponseBody.fromString(
  jsonEncode(json),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
    for (final e in headers.entries) e.key: [e.value],
  },
);

/// An ADR 0003 error answer.
ResponseBody failure(
  int status,
  String code, {
  Map<String, String> headers = const {},
}) => reply({'detail': 'test', 'code': code}, status: status, headers: headers);

const sourceJson = {
  'id': '1',
  'kind': 'webdav',
  'url': 'http://nas.local/videos',
  'name': 'NAS',
  'content': 'mixed',
  'last_scan_at': null,
};

/// The daemon behind a Dio [HttpClientAdapter]: answers `'<METHOD> <path>'` from [routes], records
/// every request; a missing route is a 404, [offline] fails like a dead network.
class FakeDaemon implements HttpClientAdapter {
  FakeDaemon([Map<String, ResponseBody Function(RequestOptions)>? routes])
    : routes = {
        'GET /sources': (_) => reply([sourceJson]),
        'POST /pair': (_) =>
            reply({'device_id': 'd1', 'token': 'device-token'}),
        ...?routes,
      };

  final Map<String, ResponseBody Function(RequestOptions)> routes;
  final requests = <RequestOptions>[];
  bool offline = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (offline) {
      // What Dio's own adapter throws when the host does not answer.
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    final route = routes['${options.method} ${options.uri.path}'];
    return route == null ? failure(404, 'not_found') : route(options);
  }

  @override
  void close({bool force = false}) {}
}

/// A connector on [daemon] and [store].
DaemonConnector connector(FakeDaemon daemon, FakeStore store) =>
    DaemonConnector(store: store, httpAdapter: daemon);

/// [home] in an app with the DVL theme, as `RemoteApp` builds it.
Widget themed(Widget home) => MaterialApp(theme: dvlTheme(), home: home);
