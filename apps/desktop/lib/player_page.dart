import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'focus_style.dart';
import 'player_link.dart';

/// Full-screen playback of [media] through libmpv (media_kit). [url] is an http URL or a file path,
/// fetched with [headers] (the daemon's Bearer token). The volume is the one of [PlayerVolumeScope], so
/// it is kept from one video to the next.
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.media,
    required this.url,
    this.headers,
    this.link,
  });

  final NowPlaying media;
  final String url;
  final Map<String, String>? headers;

  /// The player channel: it is told when the media starts, where it is, and when it stops (page
  /// closed or end of the media); its `pause` and `resume` commands apply here. Null: no report.
  final PlayerLink? link;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  final _player = Player();
  late final _controller = VideoController(_player);
  final _subscriptions = <StreamSubscription<dynamic>>[];
  PlaybackSession? _session; // null until the media starts playing

  /// Called on every change of the player streams.
  void _report() {
    final link = widget.link;
    final state = _player.state;
    if (link == null) return;
    if (state.completed) {
      _session?.stop(StopReason.ended, state.position);
      return;
    }
    if (_session == null) {
      // libmpv opens the media paused: waiting for it to play avoids a false `paused` at the start.
      if (!state.playing) return;
      _session = link.started(widget.media, duration: state.duration);
    }
    _session!.report(state.position, state.duration, state.playing);
  }

  @override
  void initState() {
    super.initState();
    _player.open(Media(widget.url, httpHeaders: widget.headers));
    _subscriptions.addAll([
      _player.stream.position.listen((_) => _report()),
      _player.stream.playing.listen((_) => _report()),
      _player.stream.completed.listen((_) => _report()),
      if (widget.link case final link?)
        link.pauses.listen((pause) => pause ? _player.pause() : _player.play()),
    ]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Called again on every change of the volume: the scope is an InheritedNotifier.
    final volume = PlayerVolumeScope.of(context);
    _player.setVolume(volume.muted ? 0 : volume.level.toDouble());
  }

  @override
  void dispose() {
    // The exact position, for the resume point. Ignored when the media ended or another one started.
    _session?.stop(StopReason.stopped, _player.state.position);
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final volume = PlayerVolumeScope.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: Video(controller: _controller, controls: NoVideoControls),
          ),
          Positioned.fill(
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
                    title: widget.media.title,
                    playing: playing.data!,
                    position: position.data!,
                    duration: duration.data!,
                    volume: volume.level,
                    muted: volume.muted,
                    onPlayPause: _player.playOrPause,
                    onSeek: _player.seek,
                    onVolume: volume.setLevel,
                    onMute: volume.toggleMute,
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

/// The volume of the player, from 0 to 100, kept from one video to the next while the app runs.
class PlayerVolume extends ChangeNotifier {
  int _level = 100;
  bool _muted = false;

  int get level => _level;
  bool get muted => _muted;

  /// Sets the level (clamped to 0 to 100). Changing the volume turns the sound back on.
  void setLevel(int level) {
    _level = level.clamp(0, 100);
    _muted = false;
    notifyListeners();
  }

  void toggleMute() {
    _muted = !_muted;
    notifyListeners();
  }
}

/// Gives every page the volume of the app. `SalonApp` puts it above the navigator.
class PlayerVolumeScope extends InheritedNotifier<PlayerVolume> {
  const PlayerVolumeScope({
    super.key,
    required PlayerVolume volume,
    required super.child,
  }) : super(notifier: volume);

  static PlayerVolume of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PlayerVolumeScope>()!
      .notifier!;
}

/// Measures of the overlay, in pixels of the 1920 × 1080 design canvas (`docs/design/ui-spec.md`,
/// 6.9 and 6.12).
abstract final class _Osd {
  static const canvasHeight = 1080.0;
  static const sideMargin = 96.0;
  static const topMargin = 48.0;
  static const topVeilHeight = 220.0;
  static const bottomVeilHeight = 460.0;
  static const barHeight = 10.0;
  static const barHead = 24.0;
  static const barToTimes = 6.0;
  static const timesToControls = 24.0;
  static const bottomMargin = 84.0; // the controls end at y 996
  static const roundButton = 76.0;
  static const playButton = 100.0;
  static const controlIcon = 36.0;
  static const controlGap = 62.0;
  static const pillWidth = 380.0;
  static const pillHeight = 64.0;
  static const pillIcon = 25.0;
  static const valueGap = 16.0;
  static const focusPadding = 8.0;
  static const focusWidth =
      4.0; // the width of focusRing, until the ring of ui-spec 6.1 (#174)
}

/// Seek and volume steps of the keys and buttons.
const seekStep = Duration(seconds: 10);
const volumeStep = 5;

/// [target] kept between zero and [duration].
Duration _within(Duration target, Duration duration) => target < Duration.zero
    ? Duration.zero
    : (target > duration ? duration : target);

/// Formats a time as the player shows it: `6:12`, or `1:30:00` from an hour on.
String formatPlayerTime(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final seconds = two(d.inSeconds % 60);
  return d.inHours > 0
      ? '${d.inHours}:${two(d.inMinutes % 60)}:$seconds'
      : '${d.inMinutes}:$seconds';
}

/// The controls over the video (ui-spec 6.12): the title at the top; the seek bar with the elapsed and
/// remaining times, then the volume, back 10 s, play/pause, forward 10 s and leave at the bottom.
/// Stateless so it can be tested without libmpv.
///
/// Keys besides the arrows and Enter: Left and Right on the seek bar move by 10 seconds; anywhere in
/// the overlay, `+` and `-` change the volume by 5, `M` mutes, and the Play/Pause media key toggles.
/// Each seek and volume change is announced to the screen reader with its new value.
class PlayerOverlay extends StatelessWidget {
  const PlayerOverlay({
    super.key,
    required this.title,
    required this.playing,
    required this.position,
    required this.duration,
    required this.volume,
    required this.muted,
    required this.onPlayPause,
    required this.onSeek,
    required this.onVolume,
    required this.onMute,
    required this.onBack,
  });

  final String title;
  final bool playing;
  final Duration position;
  final Duration duration;

  /// From 0 to 100.
  final int volume;
  final bool muted;
  final VoidCallback onPlayPause;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<int> onVolume;
  final VoidCallback onMute;
  final VoidCallback onBack;

  bool get _canSeek => duration > Duration.zero;

  void _announce(BuildContext context, String message) =>
      SemanticsService.sendAnnouncement(
        View.of(context),
        message,
        TextDirection.ltr,
      );

  void _playPause(BuildContext context) {
    onPlayPause();
    _announce(context, playing ? 'Paused' : 'Playing');
  }

  void _seekBy(BuildContext context, Duration delta) {
    if (!_canSeek) return;
    final target = _within(position + delta, duration);
    onSeek(target);
    final direction = delta.isNegative ? 'Back' : 'Forward';
    _announce(
      context,
      '$direction ${delta.inSeconds.abs()} seconds, ${formatPlayerTime(target)}',
    );
  }

  void _seekTo(BuildContext context, double fraction) {
    if (!_canSeek) return;
    final target = duration * fraction.clamp(0.0, 1.0);
    onSeek(target);
    _announce(context, formatPlayerTime(target));
  }

  void _changeVolume(BuildContext context, int delta) {
    final level = (volume + delta).clamp(0, 100);
    onVolume(level);
    _announce(context, 'Volume $level %');
  }

  void _toggleMute(BuildContext context) {
    onMute();
    _announce(context, muted ? 'Sound on, volume $volume %' : 'Muted');
  }

  @override
  Widget build(BuildContext context) {
    // The overlay is laid out on the 1080-high canvas, then scaled to the screen (ui-spec 3.1), so it
    // fits any window: 720p shrinks it, 4K doubles it.
    // shortcut: a scale of its own until the whole app gets one with the default theme (#174).
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = constraints.maxHeight / _Osd.canvasHeight;
        return FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: constraints.maxWidth / scale,
            height: _Osd.canvasHeight,
            child: _content(context),
          ),
        );
      },
    );
  }

  Widget _content(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return CallbackShortcuts(
      bindings: {
        const CharacterActivator('+'): () => _changeVolume(context, volumeStep),
        const CharacterActivator('-'): () =>
            _changeVolume(context, -volumeStep),
        const CharacterActivator('m'): () => _toggleMute(context),
        const CharacterActivator('M'): () => _toggleMute(context),
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () =>
            _playPause(context),
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Veil(
            height: _Osd.topVeilHeight,
            top: true,
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  _Osd.sideMargin,
                  _Osd.topMargin,
                  _Osd.sideMargin,
                  0,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.displaySmall?.copyWith(color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
          const Spacer(),
          _Veil(
            height: _Osd.bottomVeilHeight,
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                _Osd.sideMargin,
                0,
                _Osd.sideMargin,
                _Osd.bottomMargin,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SeekBar(
                    position: position,
                    duration: duration,
                    onSeekBy: (delta) => _seekBy(context, delta),
                    onSeekTo: (fraction) => _seekTo(context, fraction),
                  ),
                  const SizedBox(height: _Osd.barToTimes),
                  _Times(position: position, duration: duration),
                  const SizedBox(height: _Osd.timesToControls),
                  _controls(context),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = Theme.of(context).textTheme.titleLarge;
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              _RoundButton(
                name: muted ? 'Sound on' : 'Mute',
                // The icon shows the state, as in most players (the name says the action).
                icon: muted ? Icons.volume_off : Icons.volume_up,
                onPressed: () => _toggleMute(context),
              ),
              const SizedBox(width: _Osd.valueGap),
              _RoundButton(
                name: 'Volume down',
                icon: Icons.remove,
                onPressed: () => _changeVolume(context, -volumeStep),
              ),
              const SizedBox(width: _Osd.valueGap),
              // The level is written, so muting does not rely on the icon alone.
              Text(
                muted ? 'Muted' : '$volume %',
                style: label?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: _Osd.valueGap),
              _RoundButton(
                name: 'Volume up',
                icon: Icons.add,
                onPressed: () => _changeVolume(context, volumeStep),
              ),
            ],
          ),
        ),
        _RoundButton(
          name: 'Back 10 seconds',
          icon: Icons.replay_10,
          onPressed: () => _seekBy(context, -seekStep),
        ),
        const SizedBox(width: _Osd.controlGap),
        IconButton(
          autofocus: true,
          tooltip: playing ? 'Pause' : 'Play',
          style: IconButton.styleFrom(
            fixedSize: const Size.square(_Osd.playButton),
            backgroundColor: colors.primary,
            foregroundColor: colors.onPrimary,
            iconSize: _Osd.controlIcon,
          ).merge(focusRing),
          // The name is also the icon's semantic label: NVDA on Windows does not read a tooltip.
          icon: Icon(
            playing ? Icons.pause : Icons.play_arrow,
            semanticLabel: playing ? 'Pause' : 'Play',
          ),
          onPressed: () => _playPause(context),
        ),
        const SizedBox(width: _Osd.controlGap),
        _RoundButton(
          name: 'Forward 10 seconds',
          icon: Icons.forward_10,
          onPressed: () => _seekBy(context, seekStep),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                fixedSize: const Size(_Osd.pillWidth, _Osd.pillHeight),
                backgroundColor: colors.surfaceContainerHighest,
                foregroundColor: colors.onSurface,
                iconSize: _Osd.pillIcon,
                textStyle: label?.copyWith(fontWeight: FontWeight.w700),
              ).merge(focusRing),
              onPressed: onBack,
              icon: const Icon(Icons.close),
              label: const Text('Leave playback'),
            ),
          ),
        ),
      ],
    );
  }
}

/// A gradient from the video to black, so the white text always sits on a dark background.
class _Veil extends StatelessWidget {
  const _Veil({required this.height, required this.top, required this.child});

  final double height;
  final bool top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // ui-spec 6.12: black 80 % at the top, 92 % at the bottom.
    final dark = Colors.black.withValues(alpha: top ? 0.8 : 0.92);
    return Container(
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: top ? Alignment.topCenter : Alignment.bottomCenter,
          end: top ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [dark, dark.withValues(alpha: 0)],
        ),
      ),
      child: child,
    );
  }
}

/// A round control of the overlay (ui-spec 6.12): white 18 % with a white icon.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.name,
    required this.icon,
    required this.onPressed,
  });

  final String name;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: name,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(_Osd.roundButton),
        backgroundColor: Colors.white.withValues(alpha: 0.18),
        foregroundColor: Colors.white,
        iconSize: _Osd.controlIcon,
      ).merge(focusRing),
      // The name is also the icon's semantic label: NVDA on Windows does not read a tooltip.
      icon: Icon(icon, semanticLabel: name),
      onPressed: onPressed,
    );
  }
}

/// The elapsed time on the left and the remaining time on the right, under the seek bar.
class _Times extends StatelessWidget {
  const _Times({required this.position, required this.duration});

  final Duration position;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleLarge
        ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700);
    final left = duration > position ? duration - position : Duration.zero;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(formatPlayerTime(position), style: style),
        Text('-${formatPlayerTime(left)}', style: style),
      ],
    );
  }
}

/// The seek bar (ui-spec 6.9, player variant). Left and Right move by [seekStep]; a click goes to that
/// point. A screen reader gets a slider whose value is « 6:12 of 14:48 ». Disabled while the duration
/// is unknown (zero), but still focusable so it can be read out.
class _SeekBar extends StatefulWidget {
  const _SeekBar({
    required this.position,
    required this.duration,
    required this.onSeekBy,
    required this.onSeekTo,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeekBy;
  final ValueChanged<double> onSeekTo;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  var _focused = false;

  bool get _enabled => widget.duration > Duration.zero;

  String _at(Duration d) =>
      '${formatPlayerTime(d)} of ${formatPlayerTime(widget.duration)}';

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_enabled || event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      widget.onSeekBy(-seekStep);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      widget.onSeekBy(seekStep);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored; // Up and Down leave the bar
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final position = widget.position;
    final duration = widget.duration;
    final fraction = _enabled
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    return Semantics(
      container: true,
      slider: true,
      label: 'Position',
      enabled: _enabled,
      value: _at(position),
      increasedValue: _enabled
          ? _at(_within(position + seekStep, duration))
          : null,
      decreasedValue: _enabled
          ? _at(_within(position - seekStep, duration))
          : null,
      onIncrease: _enabled ? () => widget.onSeekBy(seekStep) : null,
      onDecrease: _enabled ? () => widget.onSeekBy(-seekStep) : null,
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: _onKey,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth - 2 * _Osd.focusPadding;
            return GestureDetector(
              onTapDown: _enabled
                  ? (details) => widget.onSeekTo(
                      (details.localPosition.dx - _Osd.focusPadding) / width,
                    )
                  : null,
              child: Container(
                padding: const EdgeInsets.all(_Osd.focusPadding),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: _focused ? Colors.white : Colors.transparent,
                    width: _Osd.focusWidth,
                  ),
                  borderRadius: BorderRadius.circular(_Osd.barHead),
                ),
                child: SizedBox(
                  height: _Osd.barHead,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    clipBehavior: Clip.none,
                    children: [
                      _track(width, Colors.white.withValues(alpha: 0.3)),
                      _track(width * fraction, colors.primary),
                      Positioned(
                        left: width * fraction - _Osd.barHead / 2,
                        child: Container(
                          width: _Osd.barHead,
                          height: _Osd.barHead,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _track(double width, Color color) => Container(
    width: width,
    height: _Osd.barHeight,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(_Osd.barHeight / 2),
    ),
  );
}
