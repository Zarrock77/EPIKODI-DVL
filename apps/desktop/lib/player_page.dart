import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'daemon_client.dart' show DaemonException, SubtitleFile;
import 'focus_navigation.dart';
import 'focus_style.dart';
import 'playback_failure.dart';
import 'playback_monitor.dart';
import 'player_commands.dart';
import 'player_link.dart';
import 'subtitle_style.dart';
import 'track_panel.dart';

/// Builds the page that plays [media] from [url], from [start] on: the [PlayerPage], or a stand-in in
/// the tests.
typedef PlayerBuilder = Widget Function(
  NowPlaying media,
  String url,
  Duration start,
);

/// Full-screen playback of [media] through libmpv (media_kit). [url] is an http URL or a file path,
/// fetched with [headers] (the daemon's Bearer token). The volume is the one of [PlayerVolumeScope], so
/// it is kept from one video to the next. A media that cannot be played shows [PlaybackErrorView]; one
/// that ends goes back to the screen it was started from.
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.media,
    required this.url,
    this.start = Duration.zero,
    this.headers,
    this.link,
    this.subtitleFiles,
    required this.subtitleStyle,
  });

  final NowPlaying media;
  final String url;

  /// Where playback starts: a resume point, or the beginning.
  final Duration start;
  final Map<String, String>? headers;

  /// The player channel: it is told when the media starts, where it is, its tracks, and when it stops
  /// (page closed or end of the media); its commands for the media apply here. Null: no report.
  final PlayerLink? link;

  /// Asks the daemon for the subtitle files next to the video, offered in the track panel. Null for a
  /// media from outside the library. Their URLs are the daemon's, as [url] is: libmpv sends them the
  /// same [headers].
  final Future<List<SubtitleFile>> Function()? subtitleFiles;

  /// The subtitle style of the active profile: the subtitles are drawn with it, and its delay is the
  /// one playback starts with.
  final ValueListenable<SubtitleStyle> subtitleStyle;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  final _player = Player();
  late final _controller = VideoController(_player);
  // The reports and the failure: the decisions live there, so they are tested without libmpv.
  late final _monitor = PlaybackMonitor(
    media: widget.media,
    url: widget.url,
    headers: widget.headers,
    link: widget.link,
    state: () => _player.state,
    stopPlayer: _player.stop,
    onFailure: (failure) => setState(() => _failure = failure),
  );
  late final _commands = PlayerCommands(
    player: _player,
    leave: _leave,
    announce: (message) => SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      TextDirection.ltr,
    ),
  );
  final _subscriptions = <StreamSubscription<dynamic>>[];
  // What the track panel shows; it follows libmpv while the panel is open.
  final _audio = ValueNotifier(const AudioTracks());
  final _subtitles = ValueNotifier(const SubtitleTracks());
  // What the subtitles of the panel are made of, with libmpv's tracks.
  var _subtitleFiles = const <SubtitleFile>[];
  String? _subtitleId; // libmpv's `sid`; null: off
  final _loadedFiles =
      <int, String>{}; // libmpv's track id of each file loaded, by file id
  // The subtitle delay of this video: the profile's at the start, then changed in the track panel only.
  late final _delay = ValueNotifier(widget.subtitleStyle.value.delay);
  // Once the cause is known: shown instead of the overlay.
  PlaybackFailure? _failure;

  /// This page is still on the navigator: a play command did not replace it. The track panel may be
  /// open above it.
  bool get _onNavigator =>
      mounted && (ModalRoute.of(context)?.isActive ?? false);

  /// Back to the screen the media was started from, the track panel closed first, unless this page is
  /// already leaving (a play command replaced it).
  void _leave() {
    if (!_onNavigator) return;
    final page = ModalRoute.of(context);
    Navigator.of(context)
      ..popUntil((route) => route == page)
      ..pop();
  }

  void _onCompleted(bool completed) {
    _monitor.onChange();
    if (completed) _leave();
  }

  /// The tracks of the media changed: the panel lists its own audio tracks, then marks the audio
  /// descriptions once libmpv tells which ones they are.
  Future<void> _onTracks(Tracks tracks) async {
    _monitor.onTracks();
    _publishSubtitles();
    _audio.value = AudioTracks(
      tracks: [
        for (final track in tracks.audio)
          if (isMediaTrack(track.id)) track,
      ],
      selectedId: _audio.value.selectedId,
      described: _audio.value.described,
    );
    final described = await _describedAudio();
    if (!mounted) return;
    _audio.value = AudioTracks(
      tracks: _audio.value.tracks,
      selectedId: _audio.value.selectedId,
      described: described,
    );
  }

  /// libmpv's audio track changed (its `aid`), also when it chose it itself: media_kit only knows the
  /// ones set through it.
  void _onAudioSelected(String id) {
    if (!mounted) return;
    _monitor.onAudioSelected(id);
    _audio.value = AudioTracks(
      tracks: _audio.value.tracks,
      selectedId: isMediaTrack(id) ? id : null,
      described: _audio.value.described,
    );
  }

  /// libmpv's subtitles changed (its `sid`), as [_onAudioSelected].
  void _onSubtitleSelected(String id) {
    if (!mounted) return;
    _monitor.onSubtitleSelected(id);
    _subtitleId = isMediaTrack(id) ? id : null;
    _publishSubtitles();
  }

  /// The subtitles of the panel, from libmpv's tracks now: a file already loaded is listed as a file,
  /// not as a track of the media.
  void _publishSubtitles() {
    if (!mounted) return;
    final files = Set.of(_loadedFiles.values);
    _subtitles.value = SubtitleTracks(
      embedded: [
        for (final track in _player.state.tracks.subtitle)
          if (isMediaTrack(track.id) && !files.contains(track.id)) track,
      ],
      files: _subtitleFiles,
      selectedId: _subtitleId,
      loaded: Map.unmodifiable(_loadedFiles),
    );
  }

  /// The subtitle files next to the video. When the daemon cannot list them, the panel offers the
  /// media's own subtitles only.
  Future<void> _loadSubtitleFiles(
    Future<List<SubtitleFile>> Function() load,
  ) async {
    try {
      _subtitleFiles = await load();
    } on DaemonException catch (e) {
      debugPrint('Subtitle files unavailable: ${e.message}');
      return;
    }
    _publishSubtitles();
  }

  Future<void> _chooseSubtitles(SubtitleChoice choice) async {
    switch (choice) {
      case SubtitlesOff():
        await _player.setSubtitleTrack(SubtitleTrack.no());
      case EmbeddedSubtitles(:final track):
        await _player.setSubtitleTrack(track);
      case ExternalSubtitles(:final file):
        await _chooseFile(file);
    }
  }

  /// A file is loaded once (`sub-add`), the first time it is chosen; then it is a track of libmpv.
  Future<void> _chooseFile(SubtitleFile file) async {
    final id = _loadedFiles[file.id];
    for (final track in _player.state.tracks.subtitle) {
      if (track.id == id) return _player.setSubtitleTrack(track);
    }
    await _player.setSubtitleTrack(
      SubtitleTrack.uri(
        file.url,
        title: file.fileName,
        language: file.language,
      ),
    );
    // libmpv selects the file it added: its `sid` is the id of the new track.
    if (!mounted || _player.platform is! NativePlayer) return;
    final added = await (_player.platform! as NativePlayer).getProperty('sid');
    if (!mounted || !isMediaTrack(added)) return;
    _loadedFiles[file.id] = added;
    _subtitleId = added;
    _publishSubtitles();
  }

  /// The ids of the audio tracks the file flags as audio description. libmpv reads the flag
  /// (`visual-impaired` in its `track-list`), media_kit does not pass it on: it is read here, one
  /// property at a time. A libmpv without the flag answers an empty text, so no track is flagged.
  Future<Set<String>> _describedAudio() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return const {};
    // The player is disposed with the page: nothing is asked after that.
    Future<String?> read(String property) async =>
        mounted ? platform.getProperty(property) : null;
    final count = int.tryParse(await read('track-list/count') ?? '') ?? 0;
    final ids = <String>{};
    for (var i = 0; i < count; i++) {
      if (await read('track-list/$i/type') != 'audio' ||
          await read('track-list/$i/visual-impaired') != 'yes') {
        continue;
      }
      if (await read('track-list/$i/id') case final id?) ids.add(id);
    }
    return ids;
  }

  /// Gives libmpv the subtitle delay of this video (`sub-delay`, in seconds; positive shows them later).
  Future<void> _applyDelay() async {
    if (_player.platform case final NativePlayer native) {
      final seconds = _delay.value.inMilliseconds / 1000;
      await native.setProperty('sub-delay', seconds.toStringAsFixed(3));
    }
  }

  void _openTracks() => unawaited(
    showTrackPanel(
      context,
      (_) => TrackPanel(
        subtitles: _subtitles,
        audio: _audio,
        delay: _delay,
        onSubtitles: (choice) => unawaited(_chooseSubtitles(choice)),
        onAudio: _player.setAudioTrack,
        onDelay: (delay) => _delay.value = delay,
      ),
    ),
  );

  @override
  void initState() {
    super.initState();
    _player.open(
      Media(
        widget.url,
        httpHeaders: widget.headers,
        // libmpv's own `start` option: the file opens there, with no seek after it started.
        start: widget.start > Duration.zero ? widget.start : null,
      ),
    );
    _subscriptions.addAll([
      _player.stream.position.listen((_) => _monitor.onChange()),
      _player.stream.playing.listen((_) => _monitor.onChange()),
      _player.stream.completed.listen(_onCompleted),
      _player.stream.error.listen(_monitor.onError),
      _player.stream.tracks.listen(_onTracks),
      if (widget.link case final link?)
        // A page that a play command replaced is closing: it does not obey. The page under the track
        // panel does.
        link.playback.listen((command) {
          if (_onNavigator) _commands.apply(command);
        }),
    ]);
    if (widget.subtitleFiles case final load?) {
      unawaited(_loadSubtitleFiles(load));
    }
    _delay.addListener(() => unawaited(_applyDelay()));
    if (_delay.value != Duration.zero) unawaited(_applyDelay());
    // The tracks libmpv plays, also when it chose them itself (`auto`): media_kit only knows the ones
    // set through it.
    if (_player.platform case final NativePlayer native) {
      unawaited(
        native.observeProperty('aid', (id) async => _onAudioSelected(id)),
      );
      unawaited(
        native.observeProperty('sid', (id) async => _onSubtitleSelected(id)),
      );
    }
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
    _monitor
        .close(); // the exact stop, while the player still knows its position
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _audio.dispose();
    _subtitles.dispose();
    _delay.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final volume = PlayerVolumeScope.of(context);
    final failure = _failure;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: Video(
              controller: _controller,
              controls: NoVideoControls,
              // Drawn by PlayerSubtitles, above the controls (ui-spec 6.12).
              subtitleViewConfiguration: const SubtitleViewConfiguration(
                visible: false,
              ),
            ),
          ),
          if (failure != null)
            Positioned.fill(
              child: PlaybackErrorView(
                failure: failure,
                onBack: () => Navigator.of(context).pop(),
              ),
            )
          else
            Positioned.fill(
              child: StreamBuilder<bool>(
                stream: _player.stream.buffering,
                initialData: _player.state.buffering,
                builder: (context, buffering) => StreamBuilder<bool>(
                  stream: _player.stream.playing,
                  initialData: _player.state.playing,
                  builder: (context, playing) => AutoHideOverlay(
                    playing: playing.data!,
                    loading: buffering.data!,
                    onPlayPause: _player.playOrPause,
                    underlay: (context, shown) => StreamBuilder<List<String>>(
                      stream: _player.stream.subtitle,
                      initialData: _player.state.subtitle,
                      builder: (context, lines) =>
                          ValueListenableBuilder<SubtitleStyle>(
                            valueListenable: widget.subtitleStyle,
                            builder: (context, style, _) => PlayerSubtitles(
                              lines: lines.data!,
                              raised: shown,
                              style: style,
                            ),
                          ),
                    ),
                    builder: (context, playFocus) => StreamBuilder<Duration>(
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
                          playFocus: playFocus,
                          onPlayPause: _player.playOrPause,
                          onSeek: _player.seek,
                          onVolume: volume.setLevel,
                          onMute: volume.toggleMute,
                          onTracks: _openTracks,
                          onBack: () => Navigator.of(context).pop(),
                        ),
                      ),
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

  /// Sets the level (clamped to 0 to 100) and the mute at once, as the phone does. Returns what the
  /// keyboard would announce for the same change: « Muted », « Sound on, volume 40 % » or « Volume 40 % ».
  String set(int level, {required bool muted}) {
    final soundBack = _muted && !muted && level == _level;
    _level = level.clamp(0, 100);
    _muted = muted;
    notifyListeners();
    return muted
        ? 'Muted'
        : (soundBack ? 'Sound on, volume $_level %' : 'Volume $_level %');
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

/// How long the overlay stays after the last key while the video plays, and its fade (ui-spec 6.12
/// and 11).
const overlayHideDelay = Duration(seconds: 5);
const overlayFade = Duration(milliseconds: 150);

/// Shows the overlay built by [builder], and hides it [overlayHideDelay] after the last key or mouse
/// move, only while the video plays (ui-spec 6.12). It never hides by itself while the video is
/// paused or [loading], nor when a screen reader is on or animations are turned off: nothing
/// important disappears on a timer then (ui-spec 10, « Time »).
///
/// While it is hidden, the first key or click only shows it, except Play/Pause, which also plays or
/// pauses. The first Back hides it; once it is hidden, Back leaves the player. Each time it shows,
/// Play/Pause gets the focus.
class AutoHideOverlay extends StatefulWidget {
  const AutoHideOverlay({
    super.key,
    required this.playing,
    required this.loading,
    required this.onPlayPause,
    required this.builder,
    this.underlay,
  });

  final bool playing;
  final bool loading;
  final VoidCallback onPlayPause;

  /// Builds what stays under the overlay and never fades with it (the subtitles), told whether the
  /// overlay is [shown].
  final Widget Function(BuildContext context, bool shown)? underlay;

  /// Builds the overlay. Its Play/Pause control takes [playFocus].
  final Widget Function(BuildContext context, FocusNode playFocus) builder;

  /// What the screen reader reads while the overlay is hidden (with a screen reader on, only Back
  /// hides it).
  static const hiddenLabel =
      'Player controls hidden. Press any key to show them.';

  @override
  State<AutoHideOverlay> createState() => _AutoHideOverlayState();
}

class _AutoHideOverlayState extends State<AutoHideOverlay> {
  final _playFocus = FocusNode(debugLabel: 'Play/Pause');
  // Holds the focus while the overlay is hidden, so that the first key comes here. Only [_hide] gives
  // it the focus: the arrows and Tab skip it, or they would reach it, invisible, from the controls.
  final _hiddenFocus = FocusNode(
    debugLabel: 'Hidden overlay',
    skipTraversal: true,
  );
  late final _hideAction = CallbackAction<BackIntent>(
    onInvoke: (_) {
      _hide();
      return null;
    },
  );
  bool _visible = true;
  Timer? _timer;

  bool get _mayHide =>
      widget.playing && !widget.loading && !_noTimeLimit && _onTop;

  /// Nothing is open above the player. While the track panel is, the overlay stays: hiding it would
  /// take the focus out of the panel.
  bool get _onTop => ModalRoute.isCurrentOf(context) ?? true;

  /// A screen reader is on, or animations are turned off. Only Android and iOS report a screen
  /// reader (`accessibleNavigation`); on Windows and Linux, Flutter turns its semantics on when an
  /// assistive technology first asks for them, so that counts as a screen reader too.
  bool get _noTimeLimit =>
      MediaQuery.accessibleNavigationOf(context) ||
      MediaQuery.disableAnimationsOf(context) ||
      SemanticsBinding.instance.semanticsEnabled;

  @override
  void initState() {
    super.initState();
    // Every key restarts the delay, also the ones a control handles (the seek bar takes Left and
    // Right): a global handler sees them all, and lets them through. The keys of the phone too.
    HardwareKeyboard.instance.addHandler(_onAnyKey);
    remoteKeyHandlers.add(_onAnyKey);
    SemanticsBinding.instance.addSemanticsEnabledListener(_update);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update(); // the screen reader, the animation setting, or a panel above changed
  }

  @override
  void didUpdateWidget(AutoHideOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing ||
        oldWidget.loading != widget.loading) {
      _update();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    remoteKeyHandlers.remove(_onAnyKey);
    SemanticsBinding.instance.removeSemanticsEnabledListener(_update);
    _timer?.cancel();
    _playFocus.dispose();
    _hiddenFocus.dispose();
    super.dispose();
  }

  /// Paused, loading, or no time limit any more: a hidden overlay comes back.
  void _update() => !_visible && !_mayHide ? _show() : _restartTimer();

  void _restartTimer() {
    _timer?.cancel();
    _timer = _visible && _mayHide ? Timer(overlayHideDelay, _hide) : null;
  }

  void _hide() {
    _timer?.cancel();
    _hiddenFocus.requestFocus();
    setState(() => _visible = false);
  }

  void _show() {
    setState(() => _visible = true);
    _restartTimer();
    // Once the controls can take the focus again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _visible) _playFocus.requestFocus();
    });
  }

  bool _onAnyKey(KeyEvent event) {
    if (event is! KeyUpEvent && _visible) _restartTimer();
    return false;
  }

  KeyEventResult _onHiddenKey(FocusNode node, KeyEvent event) {
    // Visible: this node is an ancestor of the focused control, the keys only pass by.
    if (_visible ||
        event is KeyUpEvent ||
        backKeys.contains(event.logicalKey)) {
      return KeyEventResult
          .ignored; // Back goes on to FocusNavigation: it leaves the player
    }
    if (event.logicalKey == LogicalKeyboardKey.mediaPlayPause) {
      widget.onPlayPause();
    }
    _show();
    return KeyEventResult.handled;
  }

  void _onPointer() => _visible ? _restartTimer() : _show();

  @override
  Widget build(BuildContext context) {
    final instant = MediaQuery.disableAnimationsOf(context);
    return Actions(
      // The first Back hides the overlay. Once it is hidden, no action here: Back goes on to the one
      // of FocusNavigation, which leaves the player.
      actions: _visible
          ? {BackIntent: _hideAction}
          : const <Type, Action<Intent>>{},
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _onPointer(),
        onPointerHover: (_) => _onPointer(),
        child: Focus(
          focusNode: _hiddenFocus,
          onKeyEvent: _onHiddenKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ?widget.underlay?.call(context, _visible),
              Semantics(
                label: _visible ? null : AutoHideOverlay.hiddenLabel,
                child: AnimatedOpacity(
                  opacity: _visible ? 1 : 0,
                  duration: instant ? Duration.zero : overlayFade,
                  // A hidden control can be neither clicked nor focused.
                  child: IgnorePointer(
                    ignoring: !_visible,
                    child: ExcludeFocus(
                      excluding: !_visible,
                      child: widget.builder(context, _playFocus),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
  static const timesHeight = 28.0; // the line of titleLarge
  // From the bottom of the canvas to the top of the seek bar, at 100 % text.
  static const controls =
      bottomMargin +
      playButton +
      timesToControls +
      timesHeight +
      barToTimes +
      barHead +
      2 * (focusPadding + focusWidth);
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

/// The controls over the video (ui-spec 6.12): « Leave playback » and the title at the top; the seek
/// bar with the elapsed and remaining times, then back 10 s, play/pause, forward 10 s, the volume and
/// « Subtitles and audio » at the bottom. Stateless so it can be tested without libmpv.
///
/// Keys besides the arrows and Enter: Left and Right on the seek bar move by 10 seconds; anywhere in
/// the overlay, `+` and `-` change the volume by 5, `M` mutes, the Play/Pause media key toggles, and
/// the Menu key opens the track panel. Each seek and volume change is announced to the screen reader
/// with its new value.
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
    required this.onTracks,
    required this.onBack,
    this.playFocus,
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

  /// Opens the track panel (« Subtitles and audio », T15).
  final VoidCallback onTracks;
  final VoidCallback onBack;

  /// The focus node of Play/Pause, so that [AutoHideOverlay] can give it the focus when it shows.
  final FocusNode? playFocus;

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
  Widget build(BuildContext context) => _OnCanvas(child: _content(context));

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
        // The tracks in 2 key presses from the player (ui-spec 10, « Media »): the first key shows a
        // hidden overlay, Menu opens the panel (Menu opens the options, ui-spec 8).
        const SingleActivator(LogicalKeyboardKey.contextMenu): onTracks,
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
                child: Row(
                  children: [
                    _Pill(
                      label: 'Leave playback',
                      icon: Icons.arrow_back,
                      onPressed: onBack,
                    ),
                    const SizedBox(width: _Osd.valueGap),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.displaySmall?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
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

  /// As in most players: the playback controls, then the volume, at the left; the tracks at the right.
  Widget _controls(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = Theme.of(context).textTheme.titleLarge;
    return Row(
      children: [
        _RoundButton(
          name: 'Back 10 seconds',
          icon: Icons.replay_10,
          onPressed: () => _seekBy(context, -seekStep),
        ),
        const SizedBox(width: _Osd.controlGap),
        IconButton(
          autofocus: true,
          focusNode: playFocus,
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
        const SizedBox(width: _Osd.controlGap),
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
        const Spacer(),
        _Pill(
          label: TrackPanel.title,
          icon: Icons.subtitles_outlined,
          onPressed: onTracks,
        ),
      ],
    );
  }
}

/// A pill of the overlay (ui-spec 6.12): `surface2`, an icon and a bold label.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;

  /// Decorative: the label names the button.
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        fixedSize: const Size(_Osd.pillWidth, _Osd.pillHeight),
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
        foregroundColor: theme.colorScheme.onSurface,
        iconSize: _Osd.pillIcon,
        textStyle: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ).merge(focusRing),
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
    );
  }
}

/// The subtitles over the video (ui-spec 6.12), drawn as [style] says ([SubtitleBox]): by default a
/// black 78 % box, radius 8, centred, at most 800 wide, in bold white 40. They sit above the controls
/// while the overlay is [raised] (shown), never under them, and go down to the bottom margin when it
/// hides. Hidden from the screen reader, which would read them over the audio.
class PlayerSubtitles extends StatelessWidget {
  const PlayerSubtitles({
    super.key,
    required this.lines,
    required this.raised,
    this.style = const SubtitleStyle(),
  });

  /// The lines libmpv shows now (`Player.stream.subtitle`).
  final List<String> lines;
  final bool raised;
  final SubtitleStyle style;

  @override
  Widget build(BuildContext context) {
    final text = [
      for (final line in lines)
        if (line.trim().isNotEmpty) line.trim(),
    ].join('\n');
    return ExcludeSemantics(
      child: _OnCanvas(
        child: AnimatedPadding(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : overlayFade,
          padding: EdgeInsets.only(
            bottom: raised ? _Osd.controls + _Osd.valueGap : _Osd.bottomMargin,
          ),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: text.isEmpty ? null : SubtitleBox(text: text, style: style),
          ),
        ),
      ),
    );
  }
}

/// Lays [child] out on the 1080-high canvas, then scales it to the screen (ui-spec 3.1), so it fits
/// any window: 720p shrinks it, 4K doubles it.
/// shortcut: a scale of the player's own until the whole app gets one with the default theme (#174).
class _OnCanvas extends StatelessWidget {
  const _OnCanvas({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = constraints.maxHeight / _Osd.canvasHeight;
        return FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: constraints.maxWidth / scale,
            height: _Osd.canvasHeight,
            child: child,
          ),
        );
      },
    );
  }
}

/// Measures of the playback error, in canvas pixels: the alert of ui-spec 6.13 (E03, E05), its
/// buttons (6.2) and the width of a dialog (6.11), since the alert has none.
abstract final class _Alert {
  static const width = 980.0;
  static const padding = 28.0;
  static const radius = 18.0;
  static const edge = 3.0;
  static const icon = 28.0;
  static const title = 28.0; // Label 28
  static const body = 24.0; // Body small
  static const bodyHeight = 1.35;
  static const iconGap = 12.0;
  static const titleGap = 16.0;
  static const actionsGap = 28.0;
  static const buttonHeight = 64.0;
  static const buttonMinWidth = 200.0;
  static const buttonPadding = 24.0;
  static const buttonLabel = 24.0; // Label small
}

/// Shown instead of the overlay when the media cannot be played (ui-spec 6.13, E05): what happened and
/// what to do, then « Back to the library », which has the focus. The message is announced when the
/// view appears. It needs no player, so it can be tested without libmpv.
class PlaybackErrorView extends StatefulWidget {
  const PlaybackErrorView({
    super.key,
    required this.failure,
    required this.onBack,
  });

  final PlaybackFailure failure;
  final VoidCallback onBack;

  @override
  State<PlaybackErrorView> createState() => _PlaybackErrorViewState();
}

class _PlaybackErrorViewState extends State<PlaybackErrorView> {
  @override
  void initState() {
    super.initState();
    // Assertive: the message interrupts whatever the screen reader was reading (the focus moving to
    // the button only reads the button).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          '${widget.failure.title}. ${widget.failure.advice}',
          TextDirection.ltr,
          assertiveness: Assertiveness.assertive,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final failure = widget.failure;
    final colors = Theme.of(context).colorScheme;
    return _OnCanvas(
      child: Center(
        child: Container(
          width: _Alert.width,
          padding: const EdgeInsets.all(_Alert.padding),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(_Alert.radius),
            border: Border.all(color: colors.error, width: _Alert.edge),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The title is written in the error colour and has the alert icon: not colour alone.
              Semantics(
                header: true,
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: _Alert.icon,
                      color: colors.error,
                    ),
                    const SizedBox(width: _Alert.iconGap),
                    Expanded(
                      child: Text(
                        failure.title,
                        style: TextStyle(
                          fontSize: _Alert.title,
                          fontWeight: FontWeight.w700,
                          color: colors.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: _Alert.titleGap),
              Text(
                failure.advice,
                style: TextStyle(
                  fontSize: _Alert.body,
                  height: _Alert.bodyHeight,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: _Alert.actionsGap),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  autofocus: true,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(
                      _Alert.buttonMinWidth,
                      _Alert.buttonHeight,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: _Alert.buttonPadding,
                    ),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: _Alert.buttonLabel,
                      fontWeight: FontWeight.w700,
                    ),
                  ).merge(focusRing),
                  onPressed: widget.onBack,
                  child: const Text('Back to the library'),
                ),
              ),
            ],
          ),
        ),
      ),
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
