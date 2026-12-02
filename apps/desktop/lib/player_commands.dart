import 'package:media_kit/media_kit.dart';

import 'playback_monitor.dart' show isMediaTrack;
import 'player_link.dart';
import 'player_page.dart' show formatPlayerTime;

/// Applies the commands of the daemon (from the phone) to the player of a `PlayerPage`, and tells the
/// screen reader what changed, as the same action made with the keyboard does: a change that does not
/// follow a key press is announced (docs/desktop/accessibility.md). Apart from the page, so it is
/// tested with a fake player. The volume is the app's: `SalonApp` applies it.
class PlayerCommands {
  PlayerCommands({
    required this.player,
    required this.leave,
    required this.announce,
  });

  final Player player;

  /// Leaves the player, as its « Quit playback » button does.
  final void Function() leave;

  /// Sends a message to the screen reader.
  final void Function(String message) announce;

  void apply(PlaybackCommand command) {
    switch (command) {
      case PauseCommand(:final pause):
        pause ? player.pause() : player.play();
        announce(pause ? 'Paused' : 'Playing');
      case StopCommand():
        leave();
      case SeekCommand(:final position):
        player.seek(position);
        announce(formatPlayerTime(position));
      case AudioTrackCommand(:final id):
        // An id libmpv does not list (an older report) is ignored.
        for (final track in player.state.tracks.audio) {
          if (track.id == id && isMediaTrack(id)) {
            player.setAudioTrack(track);
            announce(
              'Audio track ${_name(track.id, track.title, track.language)}',
            );
            return;
          }
        }
      case SubtitlesCommand(id: null):
        player.setSubtitleTrack(SubtitleTrack.no());
        announce('Subtitles off');
      case SubtitlesCommand(:final id?):
        for (final track in player.state.tracks.subtitle) {
          if (track.id == id && isMediaTrack(id)) {
            player.setSubtitleTrack(track);
            announce(
              'Subtitles ${_name(track.id, track.title, track.language)}',
            );
            return;
          }
        }
      case VolumeCommand():
        break; // the app's volume, applied by SalonApp
    }
  }
}

/// What the screen reader says of a track: its title, else its language, else its number.
String _name(String id, String? title, String? language) =>
    title?.isNotEmpty ?? false
    ? title!
    : (language?.isNotEmpty ?? false ? language! : id);
