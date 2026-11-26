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
    }
    _session!.report(now.position, now.duration, now.playing);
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
