import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:salon_desktop/player_commands.dart';
import 'package:salon_desktop/player_link.dart';

/// Stands for media_kit's player, which needs libmpv: records what it is asked, in order.
class FakePlayer extends Fake implements Player {
  final calls = <String>[];

  @override
  final state = const PlayerState(
    tracks: Tracks(
      audio: [
        AudioTrack('auto', null, null),
        AudioTrack('no', null, null),
        AudioTrack('1', null, 'eng'),
        AudioTrack('2', 'Comments', 'eng'),
      ],
      subtitle: [
        SubtitleTrack('auto', null, null),
        SubtitleTrack('no', null, null),
        SubtitleTrack('3', null, 'fre'),
        SubtitleTrack('4', null, null),
      ],
    ),
  );

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> seek(Duration duration) async =>
      calls.add('seek ${duration.inSeconds}');

  @override
  Future<void> setAudioTrack(AudioTrack track) async =>
      calls.add('audio ${track.id}');

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async =>
      calls.add('subtitles ${track.id}');
}

void main() {
  late FakePlayer player;
  late PlayerCommands commands;
  late List<String> announced;

  setUp(() {
    player = FakePlayer();
    announced = [];
    commands = PlayerCommands(
      player: player,
      leave: () => player.calls.add('leave'),
      announce: announced.add,
    );
  });

  test(
    'each command acts on the player and is announced as its key would be',
    () {
      for (final command in const [
        PauseCommand(pause: true),
        PauseCommand(pause: false),
        SeekCommand(Duration(minutes: 1, seconds: 15)),
        AudioTrackCommand('2'),
        AudioTrackCommand('1'),
        SubtitlesCommand('3'),
        SubtitlesCommand('4'),
        SubtitlesCommand(null),
        StopCommand(),
      ]) {
        commands.apply(command);
      }

      expect(player.calls, [
        'pause',
        'play',
        'seek 75',
        'audio 2',
        'audio 1',
        'subtitles 3',
        'subtitles 4',
        'subtitles no',
        'leave',
      ]);
      // A track is named by its title, else its language, else its id. Leaving moves the focus, which
      // the screen reader reads: nothing more is said.
      expect(announced, [
        'Paused',
        'Playing',
        '1:15',
        'Audio track Comments',
        'Audio track eng',
        'Subtitles fre',
        'Subtitles 4',
        'Subtitles off',
      ]);
    },
  );

  test('a track libmpv does not list, and the volume, are left alone', () {
    commands
      ..apply(const AudioTrackCommand('7'))
      ..apply(const SubtitlesCommand('auto')) // libmpv's own entry, not a track
      ..apply(const AudioTrackCommand('no'))
      ..apply(const VolumeCommand(level: 40, muted: false));

    expect(player.calls, isEmpty);
    expect(announced, isEmpty);
  });
}
