import 'dart:async';

import 'package:api_client/export.dart'
    show SourceOut, SourceOutContent, SourceOutKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/discovery.dart';
import 'package:salon_mobile/pairing_client.dart';
import 'package:salon_mobile/reconnect.dart';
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

/// Same rules as `SecureTokenStore`: keyed by id, else by `host:port`.
class FakeStore implements TokenStore {
  FakeStore([String? token]) {
    if (token != null) tokens[salon.baseUrl.authority] = token;
  }

  final tokens = <String, String>{};
  DaemonEndpoint? lastDaemon;

  static String _key(DaemonEndpoint d) => d.id ?? d.baseUrl.authority;

  @override
  Future<String?> read(DaemonEndpoint daemon) async =>
      tokens[_key(daemon)] ?? tokens[daemon.baseUrl.authority];

  @override
  Future<void> write(DaemonEndpoint daemon, String token) async {
    tokens[_key(daemon)] = token;
    lastDaemon = daemon;
  }

  @override
  Future<void> delete(DaemonEndpoint daemon) async {
    tokens.remove(_key(daemon));
    tokens.remove(daemon.baseUrl.authority);
    if (lastDaemon != null && _key(lastDaemon!) == _key(daemon)) {
      lastDaemon = null;
    }
  }

  @override
  Future<DaemonEndpoint?> last() async => lastDaemon;
}

/// `GET /health`: answers the id set for an address (`host:port`), throws for any other address.
class FakeProbe implements DaemonProbe {
  final ids = <String, String?>{};

  @override
  Future<String?> daemonId(DaemonEndpoint daemon) async {
    final authority = daemon.baseUrl.authority;
    if (!ids.containsKey(authority)) throw StateError('unreachable');
    return ids[authority];
  }
}

/// Answers `pair` and `sources` with the given outcomes and records the calls.
class FakeClient implements PairingClient {
  FakeClient({
    this.pairFailure,
    this.pairRetryAfter,
    this.sourcesFailure,
    this.playing = true,
    this.playerFailure,
    this.stuck = false,
  });

  PairingFailure? pairFailure;
  Duration? pairRetryAfter;
  PairingFailure? sourcesFailure;
  // Player state: [stuck] ignores commands, [playerFailure] makes every player call throw.
  bool? playing;
  PairingFailure? playerFailure;
  bool stuck;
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
  Future<List<SourceOut>> sources(DaemonEndpoint daemon, String token) async {
    tokensUsed.add(token);
    if (sourcesFailure != null) throw PairingException(sourcesFailure!);
    return const [
      SourceOut(
        id: '1',
        kind: SourceOutKind.webdav,
        url: 'http://nas.local/videos',
        name: 'NAS',
        content: SourceOutContent.mixed,
        lastScanAt: null,
      ),
    ];
  }

  @override
  Future<void> setPlaying(
    DaemonEndpoint daemon,
    String token,
    bool playing,
  ) async {
    if (playerFailure != null) throw PairingException(playerFailure!);
    if (!stuck) this.playing = playing;
  }

  @override
  Future<bool?> isPlaying(DaemonEndpoint daemon, String token) async {
    if (playerFailure != null) throw PairingException(playerFailure!);
    return playing;
  }
}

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
