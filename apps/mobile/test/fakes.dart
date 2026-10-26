import 'dart:async';

import 'package:salon_mobile/discovery.dart';
import 'package:salon_mobile/pairing_client.dart';
import 'package:salon_mobile/token_store.dart';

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

/// Answers `pair` and `sources` with the given outcomes and records the calls.
class FakeClient implements PairingClient {
  FakeClient({this.pairFailure, this.pairRetryAfter, this.sourcesFailure});

  PairingFailure? pairFailure;
  Duration? pairRetryAfter;
  PairingFailure? sourcesFailure;
  final paired = <(String, String)>[];
  final tokensUsed = <String>[];

  @override
  Future<String> pair(DaemonEndpoint daemon, String code, String name) async {
    paired.add((code, name));
    if (pairFailure != null) {
      throw PairingException(pairFailure!, retryAfter: pairRetryAfter);
    }
    return 'device-token';
  }

  @override
  Future<List<Source>> sources(DaemonEndpoint daemon, String token) async {
    tokensUsed.add(token);
    if (sourcesFailure != null) throw PairingException(sourcesFailure!);
    return const [Source(id: 's1', url: 'http://nas.local/videos')];
  }
}
