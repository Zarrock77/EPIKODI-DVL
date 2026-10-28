// Seek benchmark: opens a file through the daemon streaming route in a media_kit Player, seeks
// forward and backward, and prints how long libmpv takes to resume after each seek.
// See docs/desktop/seek-measurements.md.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:salon_desktop/daemon_client.dart';

const _daemonUrl = String.fromEnvironment(
  'DAEMON_URL',
  defaultValue: 'http://127.0.0.1:8000',
);
const _token = String.fromEnvironment('MEDIAD_LOCAL_TOKEN');
const _sourceId = String.fromEnvironment('SOURCE_ID');
const _path = String.fromEnvironment('MEDIA_PATH');

/// Time allowed to resume before a seek is reported as failed.
const _timeout = Duration(seconds: 30);

/// mpv reports the target as the position as soon as the seek starts, so a seek is over only once
/// the media has played [_progress] past the target while nothing is buffering (the resume time
/// includes those [_progress] of playback). A position before the target (old one, backward seek) or
/// after [_window] (seek ignored) does not count.
const _progress = Duration(milliseconds: 500);
const _window = Duration(seconds: 10);

Future<Duration?> _seek(Player player, Duration target) async {
  final resumed = Completer<void>();
  final sub = player.stream.position.listen((position) {
    final played = position - target;
    if (played >= _progress &&
        played <= _window &&
        !player.state.buffering &&
        !resumed.isCompleted) {
      resumed.complete();
    }
  });
  final clock = Stopwatch()..start();
  await player.seek(target);
  try {
    await resumed.future.timeout(_timeout);
    return clock.elapsed;
  } on TimeoutException {
    return null;
  } finally {
    await sub.cancel();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (_token.isEmpty || _sourceId.isEmpty || _path.isEmpty) {
    stderr.writeln(
      'Define MEDIAD_LOCAL_TOKEN, SOURCE_ID and MEDIA_PATH with --dart-define.',
    );
    exit(2);
  }
  final client = HttpDaemonClient(_daemonUrl, token: _token);
  final player = Player();
  // libmpv decodes no video until a Video widget shows it, as in the app.
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Video(controller: VideoController(player)),
    ),
  );
  var failed = false;
  try {
    final duration = player.stream.duration.firstWhere(
      (d) => d > Duration.zero,
    );
    await player.open(
      Media(
        client.streamUrl(_sourceId, _path),
        httpHeaders: client.authHeaders,
      ),
    );
    final total = await duration.timeout(_timeout);
    await player.stream.position
        .firstWhere((p) => p > const Duration(seconds: 3))
        .timeout(_timeout);

    final targets = <String, Duration>{
      '10%': total * 0.10,
      '90%': total * 0.90,
      '50%': total * 0.50,
      '5%': total * 0.05,
    };
    final rows = <(String, Duration, Duration?)>[];
    for (final MapEntry(:key, :value) in targets.entries) {
      rows.add((key, value, await _seek(player, value)));
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    for (final (label, offset) in [('+30 s', 30), ('-30 s', -30)]) {
      final target = player.state.position + Duration(seconds: offset);
      rows.add((label, target, await _seek(player, target)));
      await Future<void>.delayed(const Duration(seconds: 3));
    }

    print(
      'Seek target | Position   | Resume time (target + ${_progress.inMilliseconds} ms played)',
    );
    print('------------|------------|------------');
    for (final (label, target, took) in rows) {
      final position = target.toString().split('.').first;
      print(
        '${label.padRight(11)} | ${position.padRight(10)} | ${took == null ? 'FAILED (> ${_timeout.inSeconds} s)' : '${took.inMilliseconds} ms'}',
      );
    }
    final times = [
      for (final (_, _, took) in rows)
        if (took != null) took.inMilliseconds,
    ]..sort();
    failed = times.length < rows.length;
    if (times.isNotEmpty) {
      print(
        'median: ${times[times.length ~/ 2]} ms, max: ${times.last} ms, duration: ${total.inSeconds} s',
      );
    }
  } on TimeoutException {
    print('FAILED: the file did not start within ${_timeout.inSeconds} s');
    failed = true;
  } finally {
    await player.dispose();
  }
  exit(failed ? 1 : 0);
}
