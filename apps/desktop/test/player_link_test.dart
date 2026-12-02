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
  final sockets = <WebSocket>[];

  /// What the player sent, one list per connection.
  final received = <List<Object?>>[];

  /// Connections after the first one wait for it before they are accepted.
  Future<void> admitLater = Future.value();

  String get url => 'http://127.0.0.1:${_server.port}';

  void serve({String? greeting, bool hangUp = false}) {
    _server.listen((request) async {
      paths.add(request.uri.path);
      authorizations.add(request.headers.value('Authorization'));
      if (paths.length > 1) await admitLater;
      final socket = await WebSocketTransformer.upgrade(request);
      final messages = <Object?>[];
      received.add(messages);
      sockets.add(socket);
      socket.listen((m) => messages.add(jsonDecode(m as String)));
      if (greeting != null) socket.add(greeting);
      connections.add(socket);
      if (hangUp) await socket.close();
    });
  }

  /// The messages of [connection] once [last] came: the messages sent before it are there too.
  Future<List<Object?>> sentUntil(Object last, {int connection = 0}) async {
    final arrived = equals(last);
    await until(
      () =>
          received.length > connection &&
          received[connection].isNotEmpty &&
          arrived.matches(received[connection].last, {}),
    );
    return received[connection];
  }

  Future<void> stop() => _server.close(force: true);
}

Future<void> until(bool Function() condition) async {
  for (var i = 0; !condition(); i++) {
    if (i == 500) fail('timed out after 5 s');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

String play(String title) => jsonEncode({
  'type': 'play',
  'url': 'http://nas/$title.mp4',
  'title': title,
});

const spring = NowPlaying(mediaId: '42', title: 'Spring', kind: 'movie');
const minute = Duration(minutes: 1);
Duration ms(int milliseconds) => Duration(milliseconds: milliseconds);

const english = MediaTracks(
  audio: [
    MediaTrack('1', language: 'eng'),
    MediaTrack('2', title: 'Comments'),
  ],
  subtitles: [MediaTrack('3', language: 'fre')],
  audioId: '1',
);
const englishJson = {
  'type': 'tracks',
  'audio': [
    {'id': '1', 'language': 'eng', 'title': null},
    {'id': '2', 'language': null, 'title': 'Comments'},
  ],
  'subtitles': [
    {'id': '3', 'language': 'fre', 'title': null},
  ],
  'audio_id': '1',
  'subtitle_id': null,
};

/// A command as a short text, to compare them.
String describe(PlaybackCommand command) => switch (command) {
  PauseCommand(:final pause) => pause ? 'pause' : 'resume',
  StopCommand() => 'stop',
  SeekCommand(:final position) => 'seek ${position.inMilliseconds}',
  VolumeCommand(:final level, :final muted) => 'volume $level $muted',
  AudioTrackCommand(:final id) => 'audio $id',
  SubtitlesCommand(:final id) => 'subtitles $id',
};

void main() {
  late FakeDaemon daemon;
  late PlayerLink link;

  setUp(() async => daemon = await FakeDaemon.start());
  tearDown(() async {
    await link.close();
    await daemon.stop();
  });

  /// Starts a link and waits for the daemon's greeting: what it sends from then on reaches the daemon.
  Future<void> connect({
    Duration retryDelay = const Duration(seconds: 2),
  }) async {
    daemon.serve(greeting: play('Spring'));
    link = PlayerLink(daemon.url, retryDelay: retryDelay)..start();
    await link.commands.first.timeout(const Duration(seconds: 5));
  }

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

  test('turns the commands for the media and the volume into the playback stream, and ignores malformed ones', () async {
    daemon.serve();
    link = PlayerLink(daemon.url)..start();
    final socket = await daemon.connections.stream.first;
    final commands = link.playback.take(8).toList();

    for (final message in [
      {'type': 'pause'},
      {'type': 'resume'},
      {'type': 'stop'},
      {'type': 'seek', 'position_ms': 60000},
      {'type': 'seek', 'position_ms': -1},
      {'type': 'seek', 'position_ms': '60000'},
      {
        'type': 'seek',
        'position_ms': 9223372036854775807,
      }, // more than a Duration holds
      {'type': 'volume', 'level': 40, 'muted': false},
      {'type': 'volume', 'level': 101, 'muted': false},
      {'type': 'volume', 'level': 40},
      {'type': 'audio_track', 'id': '2'},
      {'type': 'audio_track', 'id': 2},
      {'type': 'subtitles'}, // `id` is required, null turns them off
      {'type': 'subtitles', 'id': null},
      {'type': 'subtitles', 'id': '3'},
    ]) {
      socket.add(jsonEncode(message));
    }

    final received = await commands.timeout(const Duration(seconds: 5));
    expect(received.map(describe), [
      'pause',
      'resume',
      'stop',
      'seek 60000',
      'volume 40 false',
      'audio 2',
      'subtitles null',
      'subtitles 3',
    ]);
  });

  test(
    'reports the tracks once per change, and nothing after the media stopped',
    () async {
      await connect();
      link.started(spring, duration: minute)
        ..reportTracks(english)
        ..reportTracks(english) // the same: not sent again
        ..reportTracks(
          const MediaTracks(
            audio: [
              MediaTrack('1', language: 'eng'),
              MediaTrack('2', title: 'Comments'),
            ],
            subtitles: [MediaTrack('3', language: 'fre')],
            audioId: '2',
            subtitleId: '3',
          ),
        )
        ..stop(StopReason.stopped, ms(500))
        ..reportTracks(english); // over: dropped

      final sent = await daemon.sentUntil({
        'type': 'stopped',
        'reason': 'stopped',
        'position_ms': 500,
      });
      expect(sent.skip(1).toList(), [
        // after `started`
        englishJson,
        {...englishJson, 'audio_id': '2', 'subtitle_id': '3'},
        {'type': 'stopped', 'reason': 'stopped', 'position_ms': 500},
      ]);
    },
  );

  test(
    'turns key commands into the keys stream, and ignores an unknown key',
    () async {
      daemon.serve();
      link = PlayerLink(daemon.url)..start();
      final socket = await daemon.connections.stream.first;
      final keys = link.keys.take(2).toList();

      socket
        ..add('{"type":"key","key":"down"}')
        ..add('{"type":"key","key":"enter"}')
        ..add('{"type":"key"}')
        ..add('{"type":"key","key":"play_pause"}');

      expect(await keys.timeout(const Duration(seconds: 5)), [
        RemoteKey.down,
        RemoteKey.playPause,
      ]);
    },
  );

  test('reports the start, the position once per second, pause, resume and the end, each once', () async {
    await connect();

    link.started(spring, duration: minute)
      ..report(ms(400), minute, true) // second 0, where `started` put it
      ..report(ms(1200), minute, true)
      ..report(ms(1700), minute, true) // same second
      ..report(ms(2100), minute, true)
      ..report(ms(2200), minute, false)
      ..report(ms(2200), minute, false) // nothing changed
      ..report(ms(12200), minute, false) // a seek while paused
      ..report(ms(12300), minute, true)
      ..stop(StopReason.ended, minute)
      ..report(minute, minute, false); // over: dropped

    expect(
      await daemon.sentUntil({
        'type': 'stopped',
        'reason': 'ended',
        'position_ms': 60000,
      }),
      [
        {
          'type': 'started',
          'media_id': '42',
          'title': 'Spring',
          'kind': 'movie',
          'duration_ms': 60000,
        },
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
        {'type': 'paused', 'position_ms': 2200},
        {
          'type': 'position',
          'position_ms': 12200,
          'duration_ms': 60000,
          'playing': false,
        },
        {'type': 'resumed', 'position_ms': 12300},
        {'type': 'stopped', 'reason': 'ended', 'position_ms': 60000},
      ],
    );
  });

  test(
    'a media from outside the library has no id, and its stop gives its reason',
    () async {
      await connect();

      link.started(const NowPlaying(title: 'Cast', kind: 'video'))
        ..stop(StopReason.error, ms(900))
        ..stop(StopReason.stopped, ms(900)); // already over: dropped

      expect(
        await daemon.sentUntil({
          'type': 'stopped',
          'reason': 'error',
          'position_ms': 900,
        }),
        [
          {
            'type': 'started',
            'media_id': null,
            'title': 'Cast',
            'kind': 'video',
            'duration_ms': 0,
          },
          {'type': 'stopped', 'reason': 'error', 'position_ms': 900},
        ],
      );
    },
  );

  test('reports an error with its code and its detail cut to 500 characters, then the stop', () async {
    await connect();

    link.started(spring, duration: minute)
      ..reportError('not_found', 'x' * 600)
      ..stop(StopReason.error, Duration.zero)
      ..reportError('late', 'over: dropped');

    expect(
      await daemon.sentUntil({
        'type': 'stopped',
        'reason': 'error',
        'position_ms': 0,
      }),
      [
        {
          'type': 'started',
          'media_id': '42',
          'title': 'Spring',
          'kind': 'movie',
          'duration_ms': 60000,
        },
        {'type': 'error', 'code': 'not_found', 'detail': 'x' * 500},
        {'type': 'stopped', 'reason': 'error', 'position_ms': 0},
      ],
    );
  });

  test('reports the volume when it changes, once', () async {
    await connect();

    link
      ..reportVolume(80, false)
      ..reportVolume(80, false)
      ..reportVolume(80, true);

    expect(
      await daemon.sentUntil({'type': 'volume', 'level': 80, 'muted': true}),
      [
        {'type': 'volume', 'level': 80, 'muted': false},
        {'type': 'volume', 'level': 80, 'muted': true},
      ],
    );
  });

  test('a session replaced by a newer media is stopped at its last position, then reports nothing more', () async {
    await connect();

    final first = link.started(spring)..report(ms(5382), minute, true);
    final second = link.started(const NowPlaying(title: 'Cast', kind: 'video'));
    first
      ..report(ms(5400), minute, true) // the page that is closing
      ..stop(StopReason.stopped, ms(5400));
    second.report(ms(1000), minute, true);

    final sent = await daemon.sentUntil({
      'type': 'position',
      'position_ms': 1000,
      'duration_ms': 60000,
      'playing': true,
    });

    expect(sent.map((m) => (m! as Map)['type']), [
      'started',
      'position',
      'stopped',
      'started',
      'position',
    ]);
    // Its exact position, not a whole second made up by the daemon.
    expect(sent[2], {
      'type': 'stopped',
      'reason': 'stopped',
      'position_ms': 5382,
    });
  });

  test('sends nothing while disconnected, then the current state after the reconnection', () async {
    await connect(retryDelay: const Duration(milliseconds: 50));
    link.reportVolume(70, false);
    final session = link.started(spring, duration: minute)
      ..report(ms(3400), minute, true);
    await daemon.sentUntil({
      'type': 'position',
      'position_ms': 3400,
      'duration_ms': 60000,
      'playing': true,
    });

    // The daemon drops the link, and holds the next connection: the link is disconnected meanwhile.
    final admit = Completer<void>();
    daemon.admitLater = admit.future;
    await daemon.sockets.first.close();
    await until(() => daemon.paths.length == 2);
    session
      ..report(ms(5200), minute, true)
      ..report(ms(6100), minute, false)
      ..reportTracks(english);
    link.reportVolume(60, true);
    admit.complete();
    await daemon.sentUntil(englishJson, connection: 1);

    session.report(ms(6500), minute, true); // the reports go on from there
    final sent = await daemon.sentUntil({
      'type': 'resumed',
      'position_ms': 6500,
    }, connection: 1);

    expect(sent, [
      {'type': 'volume', 'level': 60, 'muted': true},
      {
        'type': 'started',
        'media_id': '42',
        'title': 'Spring',
        'kind': 'movie',
        'duration_ms': 60000,
      },
      {'type': 'paused', 'position_ms': 6100},
      englishJson,
      {'type': 'resumed', 'position_ms': 6500},
    ]);
  });

  test('closing the link reports the media as stopped by the user', () async {
    await connect();
    link.started(spring, duration: minute).report(ms(4200), minute, true);

    await link.close();

    expect(
      await daemon.sentUntil({
        'type': 'stopped',
        'reason': 'stopped',
        'position_ms': 4200,
      }),
      hasLength(3), // started, position, stopped
    );
  });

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
    link = PlayerLink('http://127.0.0.1:1')..reportVolume(50, false);
    // Must not throw.
    link.started(spring)
      ..report(ms(1500), minute, true)
      ..stop(StopReason.stopped, ms(1500));
  });
}
