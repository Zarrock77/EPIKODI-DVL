import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/player_link.dart';

/// A stand-in for the daemon: a real WebSocket server on the loopback interface.
class FakeDaemon {
  FakeDaemon._(this._server);

  static Future<FakeDaemon> start() async =>
      FakeDaemon._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final paths = <String>[];
  final authorizations = <String?>[];
  final connections = StreamController<WebSocket>.broadcast();

  String get url => 'http://127.0.0.1:${_server.port}';

  void serve({String? greeting, bool hangUp = false}) {
    _server.listen((request) async {
      paths.add(request.uri.path);
      authorizations.add(request.headers.value('Authorization'));
      final socket = await WebSocketTransformer.upgrade(request);
      if (greeting != null) socket.add(greeting);
      connections.add(socket);
      if (hangUp) await socket.close();
    });
  }

  Future<void> stop() => _server.close(force: true);
}

String play(String title) => jsonEncode({
  'type': 'play',
  'url': 'http://nas/$title.mp4',
  'title': title,
});

void main() {
  late FakeDaemon daemon;
  late PlayerLink link;

  setUp(() async => daemon = await FakeDaemon.start());
  tearDown(() async {
    await link.close();
    await daemon.stop();
  });

  test('registers on /ws/player and receives play commands', () async {
    daemon.serve(greeting: play('Spring'));
    link = PlayerLink(daemon.url)..start();

    final command = await link.commands.first.timeout(
      const Duration(seconds: 5),
    );

    expect(daemon.paths, ['/ws/player']);
    expect(command.title, 'Spring');
    expect(command.url, 'http://nas/Spring.mp4');
  });

  test('sends the local token in the handshake', () async {
    daemon.serve(greeting: play('Spring'));
    link = PlayerLink(daemon.url, token: 'abc')..start();

    await link.commands.first.timeout(const Duration(seconds: 5));

    expect(daemon.authorizations, ['Bearer abc']);
  });

  test(
    'reconnects with the new token after the daemon was started again',
    () async {
      daemon.serve(hangUp: true);
      link = PlayerLink(
        daemon.url,
        token: 'old',
        retryDelay: const Duration(milliseconds: 50),
      )..start();
      await daemon.connections.stream.first.timeout(const Duration(seconds: 5));

      link.token = 'new';
      await daemon.connections.stream
          .firstWhere((_) => daemon.authorizations.last == 'Bearer new')
          .timeout(const Duration(seconds: 5));

      expect(daemon.authorizations.first, 'Bearer old');
    },
  );

  test('ignores messages that are not valid play commands', () async {
    daemon.serve();
    link = PlayerLink(daemon.url)..start();
    final socket = await daemon.connections.stream.first;
    final received = <PlayCommand>[];
    link.commands.listen(received.add);

    for (final junk in [
      'not json',
      '[]',
      '{"type":"volume"}',
      '{"type":"play","url":1,"title":"x"}',
    ]) {
      socket.add(junk);
    }
    socket.add(play('Last'));
    await link.commands.first.timeout(const Duration(seconds: 5));

    expect(received.map((c) => c.title), ['Last']);
  });

  test('turns pause and resume commands into the pauses stream', () async {
    daemon.serve();
    link = PlayerLink(daemon.url)..start();
    final socket = await daemon.connections.stream.first;
    final pauses = link.pauses.take(2).toList();

    socket
      ..add('{"type":"pause"}')
      ..add('{"type":"resume"}');

    expect(await pauses.timeout(const Duration(seconds: 5)), [true, false]);
  });

  test(
    'reports the position once per second and when the playing state changes',
    () async {
      daemon.serve(greeting: play('Spring'));
      link = PlayerLink(daemon.url)..start();
      final socket = await daemon.connections.stream.first;
      final reports = <Map<String, dynamic>>[];
      socket.listen(
        (m) => reports.add(jsonDecode(m as String) as Map<String, dynamic>),
      );
      await link.commands.first.timeout(
        const Duration(seconds: 5),
      ); // the link is now connected

      const total = Duration(minutes: 1);
      link
        ..report(const Duration(milliseconds: 1200), total, true)
        ..report(
          const Duration(milliseconds: 1700),
          total,
          true,
        ) // same second: skipped
        ..report(const Duration(milliseconds: 2100), total, true)
        ..report(
          const Duration(milliseconds: 2200),
          total,
          false,
        ); // paused: sent at once
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(reports, [
        {
          'type': 'position',
          'position_ms': 1200,
          'duration_ms': 60000,
          'playing': true,
        },
        {
          'type': 'position',
          'position_ms': 2100,
          'duration_ms': 60000,
          'playing': true,
        },
        {
          'type': 'position',
          'position_ms': 2200,
          'duration_ms': 60000,
          'playing': false,
        },
      ]);
    },
  );

  test('reconnects when the daemon drops the connection', () async {
    daemon.serve(hangUp: true);
    link = PlayerLink(daemon.url, retryDelay: const Duration(milliseconds: 50))
      ..start();

    await daemon.connections.stream
        .take(2)
        .toList()
        .timeout(const Duration(seconds: 5));

    expect(daemon.paths, ['/ws/player', '/ws/player']);
  });

  test('reporting while disconnected does nothing', () {
    link = PlayerLink('http://127.0.0.1:1');
    link.report(Duration.zero, Duration.zero, true); // must not throw
  });
}
