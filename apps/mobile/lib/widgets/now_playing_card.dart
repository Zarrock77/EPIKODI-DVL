import 'package:api_client/export.dart' as api;
import 'package:flutter/material.dart';

import '../connection/daemon_session.dart';
import '../connection/player_link.dart';
import '../theme/dvl_theme.dart';

// The card of ui-spec 9.
const _thumbnail = 64.0;
const _thumbnailRadius = 10.0;
const _cardRadius = 16.0;
const _cardPadding = 14.0;
const _barHeight = 6.0;

/// What plays on the TV and how far it is (ui-spec section 9), live from [DaemonSession.player].
class NowPlayingCard extends StatefulWidget {
  const NowPlayingCard({super.key, required this.session});

  final DaemonSession session;

  @override
  State<NowPlayingCard> createState() => _NowPlayingCardState();
}

class _NowPlayingCardState extends State<NowPlayingCard> {
  /// The title or state said last, to announce only when it changes, never the position.
  String? _headline;

  /// Counts the returns of the connection: a poster that failed is asked again after each one.
  int _returns = 0;
  bool _wasReconnecting = true;

  @override
  Widget build(BuildContext context) {
    // A third of the screen at most, then it scrolls: a large text must not push the tab away.
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height / 3,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: DvlSizes.sideMargin,
          vertical: 8,
        ),
        child: ValueListenableBuilder(
          valueListenable: widget.session.player,
          builder: _card,
        ),
      ),
    );
  }

  Widget _card(BuildContext context, PlayerState state, Widget? _) {
    final dvl = DvlTheme.of(context);
    final reconnecting = state.link == LinkState.reconnecting;
    final playback = state.playback;

    final String headline;
    String? detail;
    String? spoken;
    String? announced; // without the position: the TV does not know it yet when a media starts
    if (playback != null) {
      headline = playback.title ?? 'Unknown title';
      final word = reconnecting
          ? 'Reconnecting'
          : playback.playing
          ? 'Playing'
          : 'Paused';
      final position = _clock(playback.positionMs);
      final duration = playback.durationMs > 0
          ? _clock(playback.durationMs)
          : null;
      announced = '$headline, ${word.toLowerCase()}';
      detail = '$word · $position${duration == null ? '' : ' / $duration'}';
      spoken =
          '$announced, $position'
          '${duration == null ? '' : ' of $duration'}';
    } else if (reconnecting) {
      headline = 'Reconnecting to the media center';
    } else if (!state.playerConnected) {
      headline = 'DVL is closed on the TV';
      detail = 'Open it to play something';
    } else {
      headline = 'Nothing playing';
    }
    spoken ??= detail == null ? headline : '$headline. $detail';

    if (_wasReconnecting && !reconnecting) _returns++;
    _wasReconnecting = reconnecting;

    final announce = _headline != null && _headline != headline;
    _headline = headline;

    // One sentence for TalkBack. A live region only in the build where the headline changes:
    // the position changes every second and must stay silent.
    return Semantics(
      container: true,
      liveRegion: announce,
      label: announce ? announced ?? spoken : spoken,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(_cardPadding),
        decoration: BoxDecoration(
          color: dvl.color.surface,
          borderRadius: BorderRadius.circular(_cardRadius),
        ),
        child: Row(
          spacing: 12,
          children: [
            _artwork(context, playback),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(headline, style: dvl.text.cardTitle),
                  if (detail != null)
                    Text(
                      detail,
                      style: dvl.text.bodySmall.copyWith(
                        color: dvl.color.textSecondary,
                      ),
                    ),
                  if (playback != null && playback.durationMs > 0)
                    LinearProgressIndicator(
                      value: (playback.positionMs / playback.durationMs).clamp(
                        0,
                        1,
                      ),
                      minHeight: _barHeight,
                      color: dvl.color.accent,
                      backgroundColor: dvl.color.surface2,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _artwork(BuildContext context, api.Playback? playback) {
    final dvl = DvlTheme.of(context);
    final path = playback?.artwork;
    final icon = ColoredBox(
      color: dvl.color.surface2,
      child: Icon(Icons.movie_outlined, color: dvl.color.textSecondary),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(_thumbnailRadius),
      child: SizedBox.square(
        dimension: _thumbnail,
        child: path == null
            ? icon
            : Image(
                key: ValueKey('$path#$_returns'),
                image: widget.session.image(path),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => icon,
              ),
      ),
    );
  }
}

/// `6:12`, or `1:02:03` from one hour.
String _clock(int ms) {
  final time = Duration(milliseconds: ms);
  String two(int n) => '$n'.padLeft(2, '0');
  final hours = time.inHours;
  final minutes = time.inMinutes % 60;
  final seconds = two(time.inSeconds % 60);
  return hours > 0 ? '$hours:${two(minutes)}:$seconds' : '$minutes:$seconds';
}
