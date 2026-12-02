import 'dart:async';

import 'package:media_kit/media_kit.dart' show PlayerState;

import 'playback_failure.dart';
import 'player_link.dart';

/// Turns what libmpv reports about one media into the reports of the player channel, and finds out
/// why a media cannot be played. `PlayerPage` owns the player and calls it on every change; this class
/// holds the decisions, apart from the page and from libmpv, so they are tested without them: the page
/// gives it the player's [state] and how to [stopPlayer].
class PlaybackMonitor {
  PlaybackMonitor({
    required this.media,
    required this.url,
    this.headers,
    this.link,
    required this.state,
    required this.stopPlayer,
    required this.onFailure,
    this.diagnose = diagnosePlaybackFailure,
  });

  final NowPlaying media;
  final String url;
  final Map<String, String>? headers;

  /// The player channel: it is told when the media starts, where it is, and when it stops. Null: no
  /// report.
  final PlayerLink? link;

  /// Called once the cause of a failure is known, unless the page closed meanwhile.
  final void Function(PlaybackFailure failure) onFailure;

  /// Finds the cause of a failure ([diagnosePlaybackFailure]; a fake in the tests).
  final Future<PlaybackFailure> Function(
    String url, {
    Map<String, String>? headers,
  })
  diagnose;

  /// The player's state now (`Player.state`).
  final PlayerState Function() state;

  /// Stops the player (`Player.stop`).
  final Future<void> Function() stopPlayer;

  PlaybackSession? _session; // null until the media starts playing
  MediaTracks? _tracks; // the last tracks seen, sent once the media starts
  String? _audioId; // libmpv's selection; null: none
  String? _subtitleId;
  // From the first opening error on: the player is stopped and reports nothing more.
  bool _failing = false;
  bool _closed = false;

  /// On every change of the player: `started` once it plays, then where it is (`position`, `paused`,
  /// `resumed`), and `stopped` with the reason `ended` once it completed.
  void onChange() {
    final link = this.link;
    final now = state();
    if (link == null || _failing || _closed) return;
    if (now.completed) {
      _session?.stop(StopReason.ended, now.position);
      return;
    }
    if (_session == null) {
      // libmpv opens the media paused: waiting for it to play avoids a false `paused` at the start.
      if (!now.playing) return;
      _session = link.started(media, duration: now.duration);
      if (_tracks case final tracks?) _session!.reportTracks(tracks);
    }
    _session!.report(now.position, now.duration, now.playing);
  }

  /// libmpv's audio track changed (its `aid` property): a track id, or `no` (or `auto` before it
  /// chose) when none plays. Reported with the tracks.
  void onAudioSelected(String id) {
    _audioId = _selected(id);
    onTracks();
  }

  /// libmpv's subtitles changed (its `sid` property), as [onAudioSelected].
  void onSubtitleSelected(String id) {
    _subtitleId = _selected(id);
    onTracks();
  }

  /// The tracks of the media or the selection changed: `tracks`, once the media started (before, they
  /// are kept for it). Each list holds the media's own tracks, without libmpv's `auto` and `no`, cut to
  /// what the daemon accepts.
  void onTracks() {
    if (link == null || _failing || _closed) return;
    final all = state().tracks;
    final tracks = MediaTracks(
      audio: _listed(all.audio.map((t) => (t.id, t.language, t.title))),
      subtitles: _listed(all.subtitle.map((t) => (t.id, t.language, t.title))),
      audioId: _audioId,
      subtitleId: _subtitleId,
    );
    _tracks = tracks;
    _session?.reportTracks(tracks);
  }

  /// An error libmpv logged. Before libmpv opened the media ([cannotOpen]), the media cannot be: the
  /// player is stopped and the cause is looked for, once. Later errors are decoders it gives up for
  /// another, a missing sound device, or glitches it plays through; a stream that breaks reaches the
  /// end of the media.
  void onError(String error) {
    if (_failing || _closed || !cannotOpen(state())) return;
    _failing = true;
    // Otherwise it keeps trying, and the media could start under the message.
    unawaited(stopPlayer());
    unawaited(_fail(error));
  }

  Future<void> _fail(String error) async {
    final failure = await diagnose(url, headers: headers);
    if (_closed) return; // [close] reported the stop already
    _session
      ?..reportError(failure.code, error)
      ..stop(StopReason.error, Duration.zero);
    onFailure(failure);
  }

  /// The page closes: `stopped` with the exact position, the resume point, or with the reason `error`
  /// when it is left while the failure is looked into. Ignored when the media ended, failed and was
  /// reported, or another one started. Nothing is reported afterwards.
  void close() {
    _closed = true;
    _session?.stop(
      _failing ? StopReason.error : StopReason.stopped,
      state().position,
    );
  }
}

/// The tracks the daemon accepts: at most 100, an id of 64 characters at most, the language and the
/// title cut to 32 and 200 characters (empty: unknown).
List<MediaTrack> _listed(Iterable<(String, String?, String?)> tracks) => [
  for (final (id, language, title) in tracks)
    if (isMediaTrack(id) && id.length <= 64)
      MediaTrack(id, language: _cut(language, 32), title: _cut(title, 200)),
].take(100).toList();

/// Whether [id] names a track of the media: libmpv also lists `auto` and `no` with the tracks.
bool isMediaTrack(String id) => id.isNotEmpty && id != 'auto' && id != 'no';

/// [id] when it names a track the daemon accepts (64 characters at most), else null.
String? _selected(String id) => isMediaTrack(id) && id.length <= 64 ? id : null;

String? _cut(String? text, int length) => text == null || text.isEmpty
    ? null
    : (text.length > length ? text.substring(0, length) : text);
