// Playback benchmark: plays a local file full screen in a media_kit Player under the app's
// PlayerOverlay, and prints which hardware decoder and which video output libmpv uses, so CPU and
// RAM can be measured from outside. Every 10 s it prints mpv's dropped and delayed frame counters.
// See docs/desktop/playback-measurements.md.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:salon_desktop/player_page.dart';

const _path = String.fromEnvironment('MEDIA_FILE');

/// mpv `--hwdec` value; empty keeps media_kit's default (`auto` on desktop).
const _hwdec = String.fromEnvironment('HWDEC');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (_path.isEmpty) {
    stderr.writeln('Define MEDIA_FILE with --dart-define.');
    exit(2);
  }
  // Level v prints the hwdec negotiation; the plugin itself prints "media_kit: VideoOutput: ..."
  // (H/W or S/W rendering) on stdout.
  final player = Player(
    configuration: const PlayerConfiguration(logLevel: MPVLogLevel.v),
  );
  final native = player.platform as NativePlayer;
  player.stream.log.listen((log) {
    final text = log.text.trim();
    if (text.startsWith('Using ') ||
        text.contains('hwdec') ||
        text.contains('adapter') ||
        text.contains('interop')) {
      print('[mpv/${log.prefix}] $text');
    }
  });
  player.stream.videoParams.listen((params) async {
    print(
      '[bench] ${params.w}x${params.h} hwdec-current=${await native.getProperty('hwdec-current')}',
    );
  });
  Timer.periodic(const Duration(seconds: 10), (_) async {
    final counters = [
      for (final name in [
        'frame-drop-count',
        'decoder-frame-drop-count',
        'vo-delayed-frame-count',
      ])
        '$name=${await native.getProperty(name)}',
    ];
    print('[bench] ${player.state.position.inSeconds} s ${counters.join(' ')}');
  });
  final controller = VideoController(
    player,
    configuration: VideoControllerConfiguration(
      hwdec: _hwdec.isEmpty ? null : _hwdec,
    ),
  );
  player.open(Media(_path));
  runApp(
    MaterialApp(
      theme: ThemeData.dark(),
      home: _BenchPage(player: player, controller: controller),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => defaultEnterNativeFullscreen(),
  );
}

/// The same layout as PlayerPage: the video, then the overlay at the bottom.
class _BenchPage extends StatelessWidget {
  const _BenchPage({required this.player, required this.controller});

  final Player player;
  final VideoController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: Video(controller: controller, controls: NoVideoControls),
          ),
          Positioned.fill(
            child: StreamBuilder<bool>(
              stream: player.stream.playing,
              initialData: player.state.playing,
              builder: (context, playing) => StreamBuilder<Duration>(
                stream: player.stream.position,
                initialData: player.state.position,
                builder: (context, position) => PlayerOverlay(
                  title: _path.split(RegExp(r'[\\/]')).last,
                  playing: playing.data!,
                  position: position.data!,
                  duration: player.state.duration,
                  volume: player.state.volume.round(),
                  muted: false, // the bench measures the rendering: the volume is not in its scope
                  onPlayPause: player.playOrPause,
                  onSeek: player.seek,
                  onVolume: (level) => player.setVolume(level.toDouble()),
                  onMute: () {},
                  onTracks: () {}, // nor the track panel
                  onBack: () => exit(0),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
