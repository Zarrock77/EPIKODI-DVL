import 'package:api_client/export.dart' as api;
import 'package:flutter/material.dart';

import '../connection/daemon_session.dart';
import '../connection/player_link.dart';
import '../connection/remote_commands.dart';
import '../connection/track_names.dart';
import '../haptics.dart';
import '../theme/dvl_theme.dart';
import '../widgets/alert_box.dart';
import '../widgets/dvl_button.dart';

/// Which tracks a [TrackSheet] lists.
enum TrackKind { subtitles, audio }

/// The subtitles or the audio tracks of what plays, live from the player state: the mark moves
/// when the TV confirms, and the list closes when the film stops.
class TrackSheet extends StatefulWidget {
  const TrackSheet({
    super.key,
    required this.kind,
    required this.session,
    required this.commands,
  });

  final TrackKind kind;
  final DaemonSession session;
  final RemoteCommands commands;

  @override
  State<TrackSheet> createState() => _TrackSheetState();
}

class _TrackSheetState extends State<TrackSheet> {
  late bool _wasPlaying;

  @override
  void initState() {
    super.initState();
    _wasPlaying = widget.session.player.value.playback != null;
    widget.session.player.addListener(_closeWhenStopped);
  }

  @override
  void dispose() {
    widget.session.player.removeListener(_closeWhenStopped);
    super.dispose();
  }

  /// Only for a film that stops: opened with nothing playing, the list says so instead.
  void _closeWhenStopped() {
    final playing = widget.session.player.value.playback != null;
    // A list already closing still listens: popping then would remove the remote.
    if (_wasPlaying && !playing && ModalRoute.isCurrentOf(context) == true) {
      Navigator.of(context).pop();
    }
    _wasPlaying = playing;
  }

  void _select(String? id) {
    haptics.press();
    widget.commands.send(
      (rest) => switch (widget.kind) {
        TrackKind.audio => rest.player.selectAudioTrack(
          body: api.AudioTrackRequest(id: id!),
        ),
        TrackKind.subtitles => rest.player.selectSubtitles(
          body: api.SubtitlesRequest(id: id),
        ),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final dvl = DvlTheme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(DvlSizes.sideMargin),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                widget.kind == TrackKind.audio ? 'Audio' : 'Subtitles',
                style: dvl.text.cardTitle,
              ),
            ),
            const SizedBox(height: DvlSizes.targetGap),
            ValueListenableBuilder(
              valueListenable: widget.session.player,
              builder: _list,
            ),
            ValueListenableBuilder(
              valueListenable: widget.commands.error,
              builder: (context, error, _) => error == null
                  ? const SizedBox.shrink()
                  : AlertBox(title: error.title, message: error.message),
            ),
            const SizedBox(height: DvlSizes.gridGap),
            DvlButton.secondary(
              label: 'Close',
              onPressed: () {
                haptics.press();
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context, PlayerState state, Widget? _) {
    final dvl = DvlTheme.of(context);
    final audio = widget.kind == TrackKind.audio;
    final tracks = state.playback?.tracks;
    final list = (audio ? tracks?.audio : tracks?.subtitles) ?? const [];
    final selected = audio ? tracks?.audioId : tracks?.subtitleId;

    // Why there is nothing to choose, when there is nothing.
    final String? why;
    if (state.link == LinkState.reconnecting) {
      why = 'Reconnecting to the media center…';
    } else if (!state.playerConnected) {
      why = 'DVL is closed on the TV.';
    } else if (state.playback == null) {
      why = 'Nothing is playing on the TV.';
    } else if (tracks == null) {
      why = 'The TV has not listed the tracks yet.';
    } else if (audio && list.length < 2) {
      why = 'There is no other audio track.';
    } else if (!audio && list.isEmpty) {
      why = 'There are no subtitles for this video.';
    } else {
      why = null;
    }

    // While reconnecting, what is known may be old: nothing to press then.
    final usable = state.link == LinkState.connected && tracks != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (why != null)
          Padding(
            padding: const EdgeInsets.only(bottom: DvlSizes.targetGap),
            child: Semantics(liveRegion: true, child: Text(why)),
          ),
        if (usable && list.isNotEmpty) ...[
          if (!audio) _row(dvl, 'None', null, selected == null),
          for (final (index, track) in list.indexed)
            _row(
              dvl,
              trackName(track, index + 1),
              track.id,
              track.id == selected,
            ),
        ],
      ],
    );
  }

  Widget _row(DvlTheme dvl, String name, String? id, bool selected) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(name),
    selected: selected,
    selectedColor: dvl.color.text,
    trailing: selected
        ? ExcludeSemantics(child: Icon(Icons.check, color: dvl.color.accent))
        : null,
    onTap: () => _select(id),
  );
}
