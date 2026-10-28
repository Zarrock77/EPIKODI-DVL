import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Full-screen playback through libmpv (media_kit). [url] is an http URL or a file path, fetched with
/// [headers] (the daemon's Bearer token). [onReport] receives the position and the playing state
/// whenever the player changes them. [pauses] pauses (true) or resumes (false) the video from outside.
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.title,
    required this.url,
    this.headers,
    this.onReport,
    this.pauses,
  });

  final String title;
  final String url;
  final Map<String, String>? headers;
  final void Function(Duration position, Duration duration, bool playing)?
  onReport;
  final Stream<bool>? pauses;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  final _player = Player();
  late final _controller = VideoController(_player);
  final _reports = <StreamSubscription<dynamic>>[];

  void _report() => widget.onReport?.call(
    _player.state.position,
    _player.state.duration,
    _player.state.playing,
  );

  @override
  void initState() {
    super.initState();
    _player.open(Media(widget.url, httpHeaders: widget.headers));
    _reports.addAll([
      _player.stream.position.listen((_) => _report()),
      _player.stream.playing.listen((_) => _report()),
      if (widget.pauses case final pauses?)
        pauses.listen((pause) => pause ? _player.pause() : _player.play()),
    ]);
  }

  @override
  void dispose() {
    for (final report in _reports) {
      report.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: Video(controller: _controller, controls: NoVideoControls),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: StreamBuilder<bool>(
              stream: _player.stream.playing,
              initialData: _player.state.playing,
              builder: (context, playing) => StreamBuilder<Duration>(
                stream: _player.stream.position,
                initialData: _player.state.position,
                builder: (context, position) => StreamBuilder<Duration>(
                  stream: _player.stream.duration,
                  initialData: _player.state.duration,
                  builder: (context, duration) => PlayerOverlay(
                    title: widget.title,
                    playing: playing.data!,
                    position: position.data!,
                    duration: duration.data!,
                    onPlayPause: _player.playOrPause,
                    onSeek: _player.seek,
                    onBack: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Title, back, play/pause and seek bar. Stateless so it can be tested without libmpv.
class PlayerOverlay extends StatelessWidget {
  const PlayerOverlay({
    super.key,
    required this.title,
    required this.playing,
    required this.position,
    required this.duration,
    required this.onPlayPause,
    required this.onSeek,
    required this.onBack,
  });

  final String title;
  final bool playing;
  final Duration position;
  final Duration duration;
  final VoidCallback onPlayPause;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onBack;

  static String _format(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = d.inHours;
    return '${h > 0 ? '$h:' : ''}${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final max = duration.inMilliseconds.toDouble();
    // The focus is shown by a thick white outline, never by color alone.
    final focusRing = ButtonStyle(
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? const BorderSide(color: Colors.white, width: 4)
            : null,
      ),
    );
    return Container(
      color: Colors.black54,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                autofocus: true,
                tooltip: 'Back to the library',
                style: focusRing,
                // The name is also the icon's semantic label: NVDA on Windows does not read a tooltip.
                icon: const Icon(
                  Icons.arrow_back,
                  semanticLabel: 'Back to the library',
                ),
                onPressed: onBack,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                tooltip: playing ? 'Pause' : 'Play',
                style: focusRing,
                icon: Icon(
                  playing ? Icons.pause : Icons.play_arrow,
                  semanticLabel: playing ? 'Pause' : 'Play',
                ),
                onPressed: onPlayPause,
              ),
              Text(_format(position)),
              Expanded(
                child: Slider(
                  label: _format(position),
                  semanticFormatterCallback: (v) =>
                      '${_format(Duration(milliseconds: v.round()))} of ${_format(duration)}',
                  value: position.inMilliseconds.clamp(0, max).toDouble(),
                  max: max > 0 ? max : 1, // a Slider needs max > min while the duration is unknown
                  onChanged: max > 0
                      ? (v) => onSeek(Duration(milliseconds: v.round()))
                      : null,
                ),
              ),
              Text(_format(duration)),
            ],
          ),
        ],
      ),
    );
  }
}
