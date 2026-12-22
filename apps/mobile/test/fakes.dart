import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

/// Same rules as `SecureTokenStore`: keyed by id, else by `host:port`; a token kept by id only
/// goes to the address in [allowed].
class FakeStore implements TokenStore {
  FakeStore([String? token]) {
    if (token != null) tokens[salon.baseUrl.authority] = token;
  }

  final tokens = <String, String>{};

  /// Id -> the `host:port` its token may be sent to.
  final allowed = <String, String>{};
  DaemonEndpoint? lastDaemon;

  static String _key(DaemonEndpoint d) => d.id ?? d.baseUrl.authority;

  @override
  Future<String?> read(DaemonEndpoint daemon) async {
    final token = tokens[_key(daemon)];
    final id = daemon.id;
    if (token == null || id == null) return token;
    return allowed[id] == daemon.baseUrl.authority ? token : null;
  }

  @override
  Future<void> write(DaemonEndpoint daemon, String token) async {
    tokens[_key(daemon)] = token;
    if (daemon.id case final id?) {
      allowed[id] = daemon.baseUrl.authority;
      tokens.remove(daemon.baseUrl.authority);
    }
    lastDaemon = daemon;
  }

  @override
  Future<String?> pairedAddress(DaemonEndpoint daemon) async =>
      daemon.id != null && tokens.containsKey(daemon.id)
      ? allowed[daemon.id]
      : null;

  @override
  Future<void> confirmAddress(DaemonEndpoint daemon) async {
    final token = daemon.id == null ? null : tokens[daemon.id];
    if (token != null) await write(daemon, token);
  }

  @override
  Future<void> delete(DaemonEndpoint daemon) async {
    tokens.remove(_key(daemon));
    allowed.remove(daemon.id);
    final last = lastDaemon;
    if (last != null &&
        (last.baseUrl.authority == daemon.baseUrl.authority ||
            (daemon.id != null && last.id == daemon.id))) {
      lastDaemon = null;
    }
  }

  @override
  Future<DaemonEndpoint?> last() async => lastDaemon;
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
    DaemonConnector(store: store, httpAdapter: daemon, openSocket: openFake);

/// The `snapshot` of a daemon where nothing happens.
const idleSnapshot = {
  'type': 'snapshot',
  'seq': 0,
  'player_connected': false,
  'playback': null,
  'volume': null,
};

/// An event socket without a network: [send] is what the daemon says.
class FakeSocket extends Stream<dynamic> implements WebSocket {
  final _messages = StreamController<dynamic>();

  void send(Object json) => _messages.add(jsonEncode(json));

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _messages.stream.listen(onData, onError: onError, onDone: onDone);

  @override
  int? closeCode;

  @override
  Duration? pingInterval;

  @override
  Future<void> close([int? code, String? reason]) => _messages.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A daemon that answers the event socket with [idleSnapshot].
Future<WebSocket> openFake(Uri url, Map<String, dynamic> headers) async =>
    FakeSocket()..send(idleSnapshot);

/// [home] in an app with the DVL theme, as `RemoteApp` builds it.
Widget themed(Widget home) => MaterialApp(theme: dvlTheme(), home: home);

/// Stands for the camera: [read] hands a text to the scan screen as if a QR code was seen.
class FakeScanner {
  ValueChanged<String>? _onScanned;

  Widget call(ValueChanged<String> onScanned) {
    _onScanned = onScanned;
    return const SizedBox.expand();
  }

  Future<void> read(WidgetTester tester, String text) async {
    _onScanned!(text);
    await tester.pumpAndSettle();
  }
}
