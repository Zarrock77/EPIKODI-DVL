// Playback benchmark: plays a local file full screen in a media_kit Player under the app's
// PlayerOverlay, and prints which hardware decoder and which video output libmpv uses, so CPU and
// RAM can be measured from outside. See docs/desktop/playback-measurements.md.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:salon_desktop/player_page.dart';

const _path = String.fromEnvironment('MEDIA_FILE');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (_path.isEmpty) {
    stderr.writeln('Define MEDIA_FILE with --dart-define.');
    exit(2);
  }
  // Level v prints the hwdec negotiation; the plugin itself prints "media_kit: VideoOutput: ..."
  // (H/W or S/W rendering) on stdout.
  final player = Player(configuration: const PlayerConfiguration(logLevel: MPVLogLevel.v));
  player.stream.log.listen((log) {
    if (log.text.contains('Using hardware decoding') || log.text.contains('Using software decoding')) {
      print('[mpv/${log.prefix}] ${log.text.trim()}');
    }
  });
  player.stream.videoParams.listen((params) async {
    final hwdec = await (player.platform as NativePlayer).getProperty('hwdec-current');
    print('[bench] ${params.w}x${params.h} hwdec-current=$hwdec');
  });
  final controller = VideoController(player);
  player.open(Media(_path));
  runApp(MaterialApp(theme: ThemeData.dark(), home: _BenchPage(player: player, controller: controller)));
  WidgetsBinding.instance.addPostFrameCallback((_) => defaultEnterNativeFullscreen());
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
          Positioned.fill(child: Video(controller: controller, controls: NoVideoControls)),
          Align(
            alignment: Alignment.bottomCenter,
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
                  onPlayPause: player.playOrPause,
                  onSeek: player.seek,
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
