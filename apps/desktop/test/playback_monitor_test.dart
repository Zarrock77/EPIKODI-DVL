import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart'
    show AudioTrack, PlayerState, SubtitleTrack, Tracks, VideoTrack;
import 'package:salon_desktop/playback_failure.dart';
import 'package:salon_desktop/playback_monitor.dart';
import 'package:salon_desktop/player_link.dart';

import 'player_link_test.dart' show FakeDaemon, minute, ms, play, spring;

/// What libmpv lists once its demuxer opened a file: one video and one audio track.
const opened = Tracks(
  video: [
    VideoTrack('auto', null, null),
    VideoTrack('no', null, null),
    VideoTrack('1', null, null),
  ],
  audio: [
    AudioTrack('auto', null, null),
    AudioTrack('no', null, null),
    AudioTrack('2', null, null),
  ],
);

/// The monitor of the tests: [state] stands for libmpv's, and everything the monitor asks for is
/// recorded. The diagnosis is a fake unless one is given. Plain `test`s: the widget test binding
/// would replace `HttpClient`, which the real diagnosis uses.
class Page {
  Page({
    PlayerLink? link,
    String url = 'http://daemon/stream?path=a.mkv',
    Future<PlaybackFailure> Function(
      String url, {
      Map<String, String>? headers,
    })?
    diagnose,
  }) {
    monitor = PlaybackMonitor(
      media: spring,
      url: url,
      headers: const {'Authorization': 'Bearer t0k'},
      link: link,
      state: () => state,
      stopPlayer: () async {
        stops++;
      },
      onFailure: failures.add,
      diagnose: diagnose ?? _diagnose,
    );
  }

  late final PlaybackMonitor monitor;
  var state = const PlayerState();
  var stops = 0;
  final failures = <PlaybackFailure>[];
  final diagnosed = <(String, Map<String, String>?)>[];

  /// What the fake diagnosis answers; complete it later to hold the answer.
  var cause = Completer<PlaybackFailure>()..complete(PlaybackFailure.notFound);

  Future<PlaybackFailure> _diagnose(
    String url, {
    Map<String, String>? headers,
  }) {
    diagnosed.add((url, headers));
    return cause.future;
  }

  /// libmpv changed: the new [state], then a call as the page makes it on each stream event.
  void change(PlayerState Function(PlayerState state) update) {
    state = update(state);
    monitor.onChange();
  }
}

void main() {
  late FakeDaemon daemon;
  late PlayerLink link;

  // Once the link received the daemon's greeting, what it sends reaches the daemon.
  setUp(() async {
    daemon = await FakeDaemon.start();
    daemon.serve(greeting: play('Spring'));
    link = PlayerLink(daemon.url)..start();
    await link.commands.first.timeout(const Duration(seconds: 5));
  });
  tearDown(() async {
    await link.close();
    await daemon.stop();
  });

  /// A message sent after the ones under test: once it arrived, nothing else was sent before it.
  Future<List<Object?>> sentUntilVolume() {
    link.reportVolume(50, false);
    return daemon.sentUntil({'type': 'volume', 'level': 50, 'muted': false});
  }

  Map<String, Object?> started({int duration = 0}) => {
    'type': 'started',
    'media_id': '42',
    'title': 'Spring',
    'kind': 'movie',
    'duration_ms': duration,
  };

  const volume = {'type': 'volume', 'level': 50, 'muted': false};

  test(
    'reports the start once the player plays, then where it is, then the end',
    () async {
      final page = Page(link: link);

      page
        ..change((s) => s.copyWith(duration: minute)) // opened paused
        ..change((s) => s.copyWith(playing: true))
        ..change((s) => s.copyWith(position: ms(1200)))
        ..change((s) => s.copyWith(playing: false))
        ..change((s) => s.copyWith(completed: true, position: minute));

      expect(await sentUntilVolume(), [
        started(duration: 60000), // no `paused` before it
        {
          'type': 'position',
          'position_ms': 1200,
          'duration_ms': 60000,
          'playing': true,
        },
        {'type': 'paused', 'position_ms': 1200},
        {'type': 'stopped', 'reason': 'ended', 'position_ms': 60000},
        volume,
      ]);
    },
  );

  test('an error before libmpv opened the media stops the player, and reports its cause once', () async {
    // libmpv says it plays even when it cannot open the media.
    final page = Page(link: link)..change((s) => s.copyWith(playing: true));

    page.monitor
      ..onError('Failed to open http://daemon/stream?path=a.mkv.')
      ..onError('a second error'); // already failing: ignored
    await daemon.sentUntil({
      'type': 'stopped',
      'reason': 'error',
      'position_ms': 0,
    });
    page.change((s) => s.copyWith(position: ms(1500))); // stopped: nothing more

    expect(await sentUntilVolume(), [
      started(),
      {
        'type': 'error',
        'code': 'not_found',
        'detail': 'Failed to open http://daemon/stream?path=a.mkv.',
      },
      {'type': 'stopped', 'reason': 'error', 'position_ms': 0},
      volume,
    ]);
    expect(page.stops, 1);
    // The URL and the headers of the page.
    final (url, headers) = page.diagnosed.single;
    expect(url, 'http://daemon/stream?path=a.mkv');
    expect(headers, {'Authorization': 'Bearer t0k'});
    expect(page.failures, [PlaybackFailure.notFound]);
  });

  test('an error once libmpv listed the tracks is not a failure: a WebM with no duration plays on', () async {
    final page = Page(link: link)
      ..change((s) => s.copyWith(playing: true, tracks: opened));

    page.monitor
      ..onError('Could not open codec.')
      ..onError('Could not open/initialize audio device -> no sound.');
    page.change((s) => s.copyWith(position: ms(1500)));

    expect(await sentUntilVolume(), [
      started(),
      {
        'type': 'position',
        'position_ms': 1500,
        'duration_ms': 0,
        'playing': true,
      },
      volume,
    ]);
    expect(page.stops, 0);
    expect(page.diagnosed, isEmpty);
    expect(page.failures, isEmpty);
  });

  test('a play command for http:// shows an address that is not valid, and reports it', () async {
    final page = Page(
      link: link,
      url: 'http://',
      diagnose: diagnosePlaybackFailure,
    )..change((s) => s.copyWith(playing: true));

    page.monitor.onError('Failed to open http://.');

    expect(
      await daemon.sentUntil({
        'type': 'stopped',
        'reason': 'error',
        'position_ms': 0,
      }),
      [
        started(),
        {
          'type': 'error',
          'code': 'invalid_url',
          'detail': 'Failed to open http://.',
        },
        {'type': 'stopped', 'reason': 'error', 'position_ms': 0},
      ],
    );
    expect(page.failures, [PlaybackFailure.invalidAddress]);
  });

  test('left while the cause is looked for: stopped with the reason error, and the late cause is dropped', () async {
    final page = Page(link: link)..change((s) => s.copyWith(playing: true));
    page.cause = Completer();

    page.monitor
      ..onError('Failed to open http://daemon/stream?path=a.mkv.')
      ..close();
    page.cause.complete(PlaybackFailure.notFound);
    await Future<void>.delayed(Duration.zero); // the diagnosis ends

    expect(await sentUntilVolume(), [
      started(),
      {'type': 'stopped', 'reason': 'error', 'position_ms': 0},
      volume,
    ]);
    expect(page.failures, isEmpty);
  });

  test(
    'closing the page reports the exact position, then nothing more',
    () async {
      final page = Page(link: link)
        ..change((s) => s.copyWith(playing: true, duration: minute))
        ..change((s) => s.copyWith(position: ms(5382)));

      page
        ..state = page.state.copyWith(position: ms(5419))
        ..monitor.close()
        ..change((s) => s.copyWith(position: ms(6000)));
      page.monitor.onError('Failed to open'); // closed: ignored

      expect(await sentUntilVolume(), [
        started(duration: 60000),
        {
          'type': 'position',
          'position_ms': 5382,
          'duration_ms': 60000,
          'playing': true,
        },
        {'type': 'stopped', 'reason': 'stopped', 'position_ms': 5419},
        volume,
      ]);
      expect(page.stops, 0);
    },
  );

  test('with no link, a media that cannot be opened is still shown', () async {
    final page = Page()..change((s) => s.copyWith(playing: true));

    page.monitor.onError('Failed to recognize file format.');
    await Future<void>.delayed(Duration.zero); // the diagnosis ends

    expect(page.stops, 1);
    expect(page.failures, [PlaybackFailure.notFound]);
  });

  test('reports the tracks once the media plays, without the auto and no entries of libmpv, then each change', () async {
    final page = Page(link: link)
      ..state = const PlayerState(
        tracks: Tracks(
          audio: [
            AudioTrack('auto', null, null),
            AudioTrack('no', null, null),
            AudioTrack('1', null, 'eng'),
            AudioTrack('2', 'Comments', ''),
          ],
          subtitle: [
            SubtitleTrack('auto', null, null),
            SubtitleTrack('no', null, null),
            SubtitleTrack('3', '', 'fre'),
          ],
        ),
      );
    // Before the media plays: kept for `started`.
    page.monitor
      ..onTracks()
      ..onAudioSelected('auto') // libmpv has not chosen yet
      ..onAudioSelected('1')
      ..onSubtitleSelected('no');
    page
      ..change((s) => s.copyWith(playing: true, duration: minute))
      ..monitor.onSubtitleSelected('3');

    final tracks = {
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
    expect(await sentUntilVolume(), [
      started(duration: 60000),
      tracks,
      {...tracks, 'subtitle_id': '3'},
      volume,
    ]);
  });

  test('cuts the tracks to what the daemon accepts', () async {
    final page = Page(link: link)
      ..state = PlayerState(
        tracks: Tracks(
          audio: [
            AudioTrack('1', 'T' * 250, 'L' * 40),
            AudioTrack('9' * 65, null, null), // an id the daemon refuses
            for (var i = 2; i < 150; i++) AudioTrack('$i', null, null),
          ],
        ),
      );
    page
      ..change((s) => s.copyWith(playing: true))
      ..monitor.onTracks();

    final sent = await sentUntilVolume();
    final audio = (sent[1]! as Map)['audio'] as List;
    expect(audio, hasLength(100));
    expect(audio.first, {'id': '1', 'language': 'L' * 32, 'title': 'T' * 200});
    expect(audio[1], {'id': '2', 'language': null, 'title': null});
  });
}
