// Format check (#295): plays each file through the daemon streaming route in a media_kit Player, as
// the app does, and runs the steps of docs/desktop/format-checks.md: start, seek forward and back by
// the overlay's step, pause and resume, end of the file. Prints one Markdown row per file, and exits
// with 1 when a step failed or when the app would stop the file with an error. The sound is muted
// (decoded, sent to the audio output, not heard) unless SOUND is true.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/playback_failure.dart';
import 'package:salon_desktop/player_page.dart' show seekStep;

const _daemonUrl = String.fromEnvironment(
  'DAEMON_URL',
  defaultValue: 'http://127.0.0.1:8000',
);
const _token = String.fromEnvironment('MEDIAD_LOCAL_TOKEN');
const _sourceId = String.fromEnvironment('SOURCE_ID');

/// Paths in the source, as a scan returns them, separated by `|`.
const _paths = String.fromEnvironment('MEDIA_PATHS');

/// True: full volume, to hear each file. False (default): muted.
const _sound = bool.fromEnvironment('SOUND');

/// Time allowed to each step before it is reported as failed.
const _timeout = Duration(seconds: 30);

/// A seek is over once the media played [_played] past the target, without buffering (the rule of
/// seek_bench.dart: mpv gives the target as the position as soon as the seek starts). A position
/// more than [_window] past it does not count: it is still the one before a backward seek.
const _played = Duration(milliseconds: 500);
const _window = Duration(seconds: 5);

/// How long the position must hold for a pause to count.
const _held = Duration(milliseconds: 1500);

/// Polls [test] until it holds: how long that took, or null after [_timeout].
Future<Duration?> _until(bool Function() test) async {
  final clock = Stopwatch()..start();
  while (!test()) {
    if (clock.elapsed > _timeout) return null;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return clock.elapsed;
}

String _step(Duration? took) =>
    took == null ? 'FAILED' : 'ok (${took.inMilliseconds} ms)';

Future<Duration?> _seek(Player player, Duration target) async {
  await player.seek(target);
  return _until(() {
    final played = player.state.position - target;
    return played >= _played && played <= _window && !player.state.buffering;
  });
}

/// Plays [path] and returns its row of the table, and whether every step passed.
Future<(String, bool)> _check(
  HttpDaemonClient client,
  String path,
  ValueNotifier<VideoController?> screen,
) async {
  final player = Player();
  final native = player.platform as NativePlayer;
  screen.value = VideoController(
    player,
  ); // libmpv decodes no video until a Video shows it
  // Sorted as the app sorts them: an error before the media opened would stop it with a message.
  final errors = <String>{};
  final listening = player.stream.error.listen(
    (error) => errors.add(
      cannotOpen(player.state)
          ? '$error (stops the app)'
          : '$error (recovered)',
    ),
  );
  final cells = <String>[path.split('/').last];
  var passed = true;
  String record(Duration? took) {
    passed = passed && took != null;
    return _step(took);
  }

  try {
    await player.setVolume(_sound ? 100 : 0);
    await player.open(
      Media(client.streamUrl(_sourceId, path), httpHeaders: client.authHeaders),
    );
    final start = await _until(() => player.state.position > _played);
    String count(Iterable<String> ids) =>
        '${ids.where((id) => id != 'auto' && id != 'no').length}';
    final tracks = player.state.tracks;
    cells.addAll([
      await native.getProperty('file-format'),
      await native.getProperty('video-format'),
      await native.getProperty('audio-codec-name'),
      '${player.state.width}x${player.state.height}',
      '${count(tracks.audio.map((t) => t.id))} / ${count(tracks.subtitle.map((t) => t.id))}',
      await native.getProperty('hwdec-current'),
      // The audio device libmpv opened, and what it sends there: the sound leaves the player.
      '${await native.getProperty('current-ao')}, '
          '${await native.getProperty('audio-out-params/samplerate')} Hz, '
          '${await native.getProperty('audio-out-params/channel-count')} ch',
      record(start),
    ]);
    if (start == null) throw TimeoutException('no start');

    cells.add(record(await _seek(player, player.state.position + seekStep)));
    final back = player.state.position - seekStep;
    cells.add(
      record(await _seek(player, back < Duration.zero ? Duration.zero : back)),
    );

    await player.pause();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final held = player.state.position;
    await Future<void>.delayed(_held);
    final paused =
        !player.state.playing &&
        (player.state.position - held).abs() <
            const Duration(milliseconds: 100);
    await player.play();
    final resumed = await _until(() => player.state.position > held + _played);
    passed = passed && paused && resumed != null;
    cells.add(paused && resumed != null ? 'ok' : 'FAILED');

    await player.seek(player.state.duration - const Duration(seconds: 3));
    cells.add(record(await _until(() => player.state.completed)));
    cells.add(
      '${await native.getProperty('frame-drop-count')} / ${await native.getProperty('decoder-frame-drop-count')}',
    );
  } on TimeoutException {
    passed = false;
  } finally {
    await listening.cancel();
    screen.value = null;
    await player.dispose();
  }
  passed = passed && !errors.any((e) => e.endsWith('(stops the app)'));
  cells.add(errors.isEmpty ? 'none' : errors.join('; '));
  return ('| ${cells.join(' | ')} |', passed);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (_token.isEmpty || _sourceId.isEmpty || _paths.isEmpty) {
    stderr.writeln(
      'Define MEDIAD_LOCAL_TOKEN, SOURCE_ID and MEDIA_PATHS with --dart-define.',
    );
    exit(2);
  }
  final client = HttpDaemonClient(_daemonUrl, token: _token);
  final screen = ValueNotifier<VideoController?>(null);
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ValueListenableBuilder(
        valueListenable: screen,
        builder: (_, controller, _) => controller == null
            ? const SizedBox()
            : Video(controller: controller, controls: NoVideoControls),
      ),
    ),
  );
  final rows = <String>[];
  var failed = false;
  for (final path in _paths.split('|')) {
    final (row, passed) = await _check(client, path, screen);
    rows.add(row);
    failed = failed || !passed;
  }
  print(
    '${Platform.operatingSystem}, ${Platform.operatingSystemVersion}, '
    '${_sound ? 'full volume' : 'muted'}',
  );
  print(
    '| File | Container | Video | Audio | Size | Audio / subtitle tracks | Hardware decoding | Audio output | Start | Seek +10 s | Seek -10 s | Pause and resume | End | Dropped frames (output / decoder) | Errors |',
  );
  print('|${List.filled(15, '---').join('|')}|');
  rows.forEach(print);
  exit(failed ? 1 : 0);
}
