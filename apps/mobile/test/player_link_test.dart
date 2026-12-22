import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/daemon_session.dart';
import 'package:salon_mobile/connection/discovery.dart';
import 'package:salon_mobile/connection/player_link.dart';

import 'fakes.dart';

/// A stand-in for the daemon: a real WebSocket server on the loopback interface.
class Server {
  Server._(this._http) {
    _http.listen((request) async {
      paths.add(request.uri.path);
      authorizations.add(request.headers.value('Authorization'));
      if (refuse) {
        request.response.statusCode = 403;
        await request.response.close();
        return;
      }
      sockets.add(await WebSocketTransformer.upgrade(request));
      sockets.last.listen((_) {});
    });
  }

  static Future<Server> start() async =>
      Server._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _http;
  final paths = <String>[];
  final authorizations = <String?>[];
  final sockets = <WebSocket>[];
  bool refuse = false;

  int get port => _http.port;

  void send(Map<String, Object?> event) => sockets.last.add(jsonEncode(event));

  Future<void> stop() => _http.close(force: true);
}

Future<void> until(bool Function() condition) async {
  for (var i = 0; !condition(); i++) {
    if (i == 500) fail('timed out after 5 s');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Map<String, Object?> snapshot({int seq = 41, String? title = 'Spring'}) => {
  'type': 'snapshot',
  'seq': seq,
  'player_connected': true,
  'playback': title == null
      ? null
      : {
          'media_id': '42',
          'title': title,
          'kind': 'movie',
          'position_ms': 120000,
          'duration_ms': 464000,
          'playing': true,
          'tracks': null,
        },
  'volume': {'level': 70, 'muted': false},
  'queue': {'items': <Object>[], 'index': null},
  'profile_id': null,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding answers every HTTP request itself; these tests need the real loopback.
  HttpOverrides.global = null;

  late Server server;
  late FakeDaemon rest;
  late DaemonSession session;
  late PlayerLink link;

  setUp(() async {
    server = await Server.start();
    rest = FakeDaemon();
    session = DaemonSession(
      DaemonEndpoint(name: 'Test', host: '127.0.0.1', port: server.port),
      'secret',
      httpAdapter: rest,
    );
    link = session.player;
  });
  tearDown(() async {
    link.stop();
    await server.stop();
  });

  PlayerState state() => link.value;

  Future<void> connect({int seq = 41, String? title = 'Spring'}) async {
    final count = server.sockets.length;
    await until(() => server.sockets.length > count);
    server.send(snapshot(seq: seq, title: title));
    await until(
      () =>
          state().link == LinkState.connected &&
          state().playback?.title == title,
    );
  }

  test('reads the snapshot then follows the events', () async {
    link.start();
    await connect(title: null);

    expect(server.paths, ['/ws/events']);
    expect(server.authorizations, ['Bearer secret']);
    expect(state().playerConnected, isTrue);
    expect(state().volume!.level, 70);

    var seq = 41;
    void event(String type, [Map<String, Object?> fields = const {}]) =>
        server.send({'type': type, 'seq': ++seq, ...fields});

    event('playback.started', {
      'media_id': '7',
      'title': 'Sintel',
      'kind': 'movie',
      'duration_ms': 888000,
    });
    event('playback.position', {'position_ms': 1000, 'duration_ms': 888000});
    event('playback.paused', {'position_ms': 1500});
    event('something.new', {'a': 1}); // ignored, but it counts in `seq`
    event('playback.tracks', {
      'audio': [
        {'id': '1', 'language': 'eng', 'title': null},
      ],
      'subtitles': <Object>[],
      'audio_id': '1',
      'subtitle_id': null,
    });
    event('volume', {'level': 40, 'muted': true});
    await until(() => state().volume?.level == 40);

    final playback = state().playback!;
    expect(playback.title, 'Sintel');
    expect(playback.positionMs, 1500);
    expect(playback.durationMs, 888000);
    expect(playback.playing, isFalse);
    expect(playback.tracks!.audio.single.language, 'eng');
    expect(state().volume!.muted, isTrue);

    event('playback.resumed', {'position_ms': 1500});
    await until(() => state().playback!.playing);
    event('playback.stopped', {'reason': 'ended', 'position_ms': 888000});
    event('player.disconnected');
    await until(() => !state().playerConnected);
    expect(state().playback, isNull);
    expect(server.sockets, hasLength(1));
  });

  test('a cut: reconnecting, then the new snapshot replaces all', () async {
    link.start();
    await connect();

    await server.sockets.last.close();
    await until(() => state().link == LinkState.reconnecting);
    expect(state().playback!.title, 'Spring'); // the last one known

    await connect(seq: 3, title: null);
    expect(server.sockets, hasLength(2));
  });

  test('an unreadable event reconnects, it never stops the link', () async {
    link.start();
    await connect();

    server.send({'type': 'playback.position', 'seq': 42, 'position_ms': 'x'});

    await connect(seq: 50, title: 'Sintel');
  });

  test('a gap in seq reconnects at once', () async {
    final slow = PlayerLink(
      session,
      'secret',
      firstDelay: const Duration(minutes: 1),
    );
    addTearDown(slow.stop);
    link = slow..start();
    await connect();

    server.send({'type': 'player.connected', 'seq': 43});

    await connect(seq: 50, title: 'Sintel');
  });

  test('the close code 1013 reconnects with the delay, not at once', () async {
    // dart:io refuses to send 1013 (the daemon does not), so the socket is a fake one here.
    final sockets = <FakeSocket>[];
    final slow = PlayerLink(
      session,
      'secret',
      firstDelay: const Duration(milliseconds: 400),
      openSocket: (url, headers) async {
        sockets.add(FakeSocket()..send(snapshot()));
        return sockets.last;
      },
    );
    addTearDown(slow.stop);
    slow.start();
    await until(() => slow.value.link == LinkState.connected);

    sockets.single.closeCode = 1013;
    await sockets.single.close();

    // A phone the daemon keeps dropping must not loop on snapshot, drop, reconnect.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(sockets, hasLength(1));
    await until(
      () => sockets.length == 2 && slow.value.link == LinkState.connected,
    );
  });

  test('a silent outage is caught by the ping of the socket', () async {
    final socket = FakeSocket()..send(snapshot());
    final quick = PlayerLink(
      session,
      'secret',
      pingInterval: const Duration(seconds: 3),
      openSocket: (url, headers) async => socket,
    );
    addTearDown(quick.stop);
    quick.start();
    await until(() => quick.value.link == LinkState.connected);

    expect(socket.pingInterval, const Duration(seconds: 3));
  });

  test('an opening that never answers is given up and retried', () async {
    final late = Completer<WebSocket>();
    final late2 = FakeSocket();
    var openings = 0;
    final waiting = PlayerLink(
      session,
      'secret',
      connectTimeout: const Duration(milliseconds: 50),
      firstDelay: const Duration(milliseconds: 10),
      openSocket: (url, headers) {
        openings++;
        return openings == 1
            ? late.future
            : Future.value(FakeSocket()..send(snapshot()));
      },
    );
    addTearDown(waiting.stop);
    waiting.start();

    await until(() => waiting.value.link == LinkState.connected);
    expect(openings, 2);

    // The socket that opens after the timeout is closed, not leaked.
    var closed = false;
    late2.listen(null, onDone: () => closed = true);
    late.complete(late2);
    await until(() => closed);
  });

  test('a phone removed on the TV (1008) stops and unpairs', () async {
    link.start();
    await connect();

    await server.sockets.last.close(1008);
    await until(() => session.unpaired.value);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(server.paths, hasLength(1));
  });

  test('a refused handshake with a refused token unpairs', () async {
    server.refuse = true;
    rest.routes['GET /player'] = (_) => failure(401, 'unauthorized');
    link.start();

    await until(() => session.unpaired.value);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(server.paths, hasLength(1));
  });

  test('a refused handshake with a good token is retried', () async {
    server.refuse = true;
    rest.routes['GET /player'] = (_) =>
        reply({'connected': false, 'state': null});
    link.start();

    await until(() => server.paths.length > 1);
    server.refuse = false;
    await connect();
    expect(session.unpaired.value, isFalse);
  });

  test('closed in the background, back at once in front', () async {
    void lifecycle(List<AppLifecycleState> states) => states.forEach(
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged,
    );
    lifecycle([AppLifecycleState.resumed]);
    link
      ..start()
      ..start(); // never twice
    await connect();

    lifecycle([AppLifecycleState.inactive, AppLifecycleState.hidden]);
    expect(state().link, LinkState.reconnecting);
    await until(() => server.sockets.last.closeCode != null);
    lifecycle([AppLifecycleState.paused]);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(server.paths, hasLength(1));

    lifecycle([
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await connect(seq: 90, title: 'Sintel');
    expect(server.paths, hasLength(2));
  });

  test('stop leaves neither a socket nor a retry', () async {
    link.start();
    await connect();

    link.stop();

    await until(() => server.sockets.last.closeCode != null);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(server.paths, hasLength(1));
  });
}
