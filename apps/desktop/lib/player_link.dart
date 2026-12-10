import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;

/// A "play" command sent by the daemon to the registered player.
class PlayCommand {
  const PlayCommand({required this.url, required this.title});

  final String url;
  final String title;
}

/// What the player plays, as the daemon is told in `started`.
class NowPlaying {
  const NowPlaying({required this.title, required this.kind, this.mediaId});

  /// The library id of the media, or null for a media from outside the library (a play command).
  final String? mediaId;
  final String title;

  /// A short word: `movie`, `episode` or `unknown` for a library item, `video` for a play command.
  final String kind;
}

/// Plays [media] full screen from [url], from [start] on.
typedef PlayFrom = void Function(NowPlaying media, String url, Duration start);

/// Why a media is over, as the daemon is told in `stopped`.
enum StopReason { stopped, ended, error }

/// A key of the remote on the phone, relayed by the daemon (`key`, ADR 0003 section 8).
enum RemoteKey {
  up('up'),
  down('down'),
  left('left'),
  right('right'),
  ok('ok'),
  back('back'),
  home('home'),
  playPause('play_pause');

  const RemoteKey(this.wireName);

  /// The name in the `key` message.
  final String wireName;

  static final _byWireName = {for (final key in values) key.wireName: key};
}

/// The longest time a [Duration] holds, in milliseconds.
const _longestMs = 9223372036854775;

/// A command of the daemon for the media that plays, or for the volume (docs/daemon/player-channel.md).
sealed class PlaybackCommand {
  const PlaybackCommand();

  /// The command in [data], or null when it is not one or is malformed.
  static PlaybackCommand? _parse(Map<dynamic, dynamic> data) => switch (data) {
    {'type': 'pause'} => const PauseCommand(pause: true),
    {'type': 'resume'} => const PauseCommand(pause: false),
    {'type': 'stop'} => const StopCommand(),
    {'type': 'seek', 'position_ms': final int ms}
        when ms >= 0 && ms <= _longestMs =>
      SeekCommand(Duration(milliseconds: ms)),
    {'type': 'volume', 'level': final int level, 'muted': final bool muted}
        when level >= 0 && level <= 100 =>
      VolumeCommand(level: level, muted: muted),
    {'type': 'audio_track', 'id': final String id} => AudioTrackCommand(id),
    {'type': 'subtitles', 'id': final String? id} => SubtitlesCommand(id),
    _ => null,
  };
}

/// `pause` ([pause] true) or `resume`.
final class PauseCommand extends PlaybackCommand {
  const PauseCommand({required this.pause});

  final bool pause;
}

/// Leave the media, as the user would.
final class StopCommand extends PlaybackCommand {
  const StopCommand();
}

/// Go to [position], always within the media (the daemon computes it).
final class SeekCommand extends PlaybackCommand {
  const SeekCommand(this.position);

  final Duration position;
}

/// The whole volume of the app: [level] from 0 to 100, and whether it is [muted].
final class VolumeCommand extends PlaybackCommand {
  const VolumeCommand({required this.level, required this.muted});

  final int level;
  final bool muted;
}

/// Play the audio track [id], an id of the last [MediaTracks] reported.
final class AudioTrackCommand extends PlaybackCommand {
  const AudioTrackCommand(this.id);

  final String id;
}

/// Show the subtitles [id], or none when it is null.
final class SubtitlesCommand extends PlaybackCommand {
  const SubtitlesCommand(this.id);

  final String? id;
}

/// An audio or subtitle track of the media, as the `tracks` report gives it.
class MediaTrack {
  const MediaTrack(this.id, {this.language, this.title});

  /// libmpv's id of the track.
  final String id;
  final String? language;
  final String? title;

  Map<String, Object?> toJson() => {
    'id': id,
    'language': language,
    'title': title,
  };

  @override
  bool operator ==(Object other) =>
      other is MediaTrack &&
      other.id == id &&
      other.language == language &&
      other.title == title;

  @override
  int get hashCode => Object.hash(id, language, title);
}

/// The tracks of the media that plays and the selected ones (null: no audio, or subtitles off).
class MediaTracks {
  const MediaTracks({
    this.audio = const [],
    this.subtitles = const [],
    this.audioId,
    this.subtitleId,
  });

  final List<MediaTrack> audio;
  final List<MediaTrack> subtitles;
  final String? audioId;
  final String? subtitleId;

  Map<String, Object?> toJson() => {
    'type': 'tracks',
    'audio': [for (final track in audio) track.toJson()],
    'subtitles': [for (final track in subtitles) track.toJson()],
    'audio_id': audioId,
    'subtitle_id': subtitleId,
  };

  @override
  bool operator ==(Object other) =>
      other is MediaTracks &&
      listEquals(other.audio, audio) &&
      listEquals(other.subtitles, subtitles) &&
      other.audioId == audioId &&
      other.subtitleId == subtitleId;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(audio),
    Object.hashAll(subtitles),
    audioId,
    subtitleId,
  );
}

/// The channel on which this app registers as the player (`/ws/player`, protocol in docs/daemon/player-channel.md).
/// It reconnects by itself, so the daemon may start after the app or restart. It keeps what it reported
/// (the media that plays, where it is, the volume) and sends it again after each connection.
class PlayerLink {
  PlayerLink(
    String baseUrl, {
    this.token,
    this.retryDelay = const Duration(seconds: 2),
  }) {
    final base = Uri.parse(baseUrl);
    _url = base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '/ws/player',
    );
  }

  /// Local token sent in the handshake; the daemon refuses the registration without it. Read at
  /// each connection, so a new token set here is used from the next reconnection.
  String? token;
  final Duration retryDelay;
  late final Uri _url;
  final _commands = StreamController<PlayCommand>.broadcast();
  final _playback = StreamController<PlaybackCommand>.broadcast();
  final _keys = StreamController<RemoteKey>.broadcast();
  WebSocket? _socket;
  bool _closed = false;
  PlaybackSession? _session; // the media that plays, null when none does
  ({int level, bool muted})? _volume;

  Stream<PlayCommand> get commands => _commands.stream;

  /// The commands for the media that plays (pause, resume, stop, seek, tracks) and for the volume.
  Stream<PlaybackCommand> get playback => _playback.stream;

  /// The keys pressed on the remote of a phone, to handle like the matching keyboard keys.
  Stream<RemoteKey> get keys => _keys.stream;

  /// Connects, and keeps reconnecting until [close].
  void start() => unawaited(_run());

  Future<void> _run() async {
    while (!_closed) {
      try {
        final token = this.token;
        final socket = await WebSocket.connect(
          _url.toString(),
          headers: token == null ? null : {'Authorization': 'Bearer $token'},
        );
        _socket = socket;
        _sendState(); // the daemon knows nothing of us yet
        await for (final message in socket) {
          _handle(message);
        }
      } on Exception {
        // The daemon is not reachable (yet) or the connection broke: retry below.
      }
      _socket = null;
      if (!_closed) await Future<void>.delayed(retryDelay);
    }
  }

  void _handle(dynamic message) {
    if (message is! String) return;
    final Object? data;
    try {
      data = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (data is Map &&
        data['type'] == 'play' &&
        data['url'] is String &&
        data['title'] is String) {
      _commands.add(
        PlayCommand(url: data['url'] as String, title: data['title'] as String),
      );
    } else if (data is Map && data['type'] == 'key') {
      if (RemoteKey._byWireName[data['key']] case final key?) _keys.add(key);
    } else if (data is Map) {
      if (PlaybackCommand._parse(data) case final command?) {
        _playback.add(command);
      }
    }
  }

  /// Dropped while disconnected: [_sendState] catches up after the next connection.
  void _send(Map<String, Object?> message) => _socket?.add(jsonEncode(message));

  void _sendState() {
    if (_volume case (:final level, :final muted)) {
      _send({'type': 'volume', 'level': level, 'muted': muted});
    }
    _session?._sendState();
  }

  /// Tells the daemon that [media] starts playing, [duration] long (zero until known). The returned
  /// session reports the rest of its playback; it replaces the session that was playing, which is
  /// reported as stopped by the user at its last known position (a play command replaced it: the
  /// new page usually starts before the old one is closed, so the old one's own stop comes too late).
  PlaybackSession started(
    NowPlaying media, {
    Duration duration = Duration.zero,
  }) {
    _stopSession();
    final session = PlaybackSession._(this, media, duration);
    _session = session;
    _send(session._startedMessage());
    return session;
  }

  /// Tells the daemon the volume, from 0 to 100, and whether it is muted, when one of them changes.
  void reportVolume(int level, bool muted) {
    if (_volume == (level: level, muted: muted)) return;
    _volume = (level: level, muted: muted);
    _send({'type': 'volume', 'level': level, 'muted': muted});
  }

  /// Closes the connection for good. A media that still plays is reported as stopped by the user,
  /// at its last known position.
  Future<void> close() async {
    _closed = true;
    _stopSession();
    // Nothing may be added to a socket we closed (dart:io throws), so it is forgotten first.
    final socket = _socket;
    _socket = null;
    await socket?.close();
    await _commands.close();
    await _playback.close();
    await _keys.close();
  }

  /// The media that plays, if any, is over: stopped by the user at its last known position.
  void _stopSession() {
    if (_session case final session?) {
      session.stop(StopReason.stopped, session._position);
    }
  }
}

/// One media played by this app, from `started` to `stopped`. The page that plays it reports through
/// this session. Once the session stopped, or another media started, its reports are dropped: a page
/// that is still closing cannot overwrite the media that replaced it.
class PlaybackSession {
  PlaybackSession._(this._link, this.media, this._duration);

  final PlayerLink _link;
  final NowPlaying media;
  Duration _position = Duration.zero;
  Duration _duration;
  bool _playing = true; // `started` means playing, for the daemon too
  MediaTracks? _tracks; // the last tracks reported, null until known
  int _sentSecond =
      0; // the second of the last position sent; `started` puts the daemon at 0

  bool get _current => identical(_link._session, this);

  /// Where the player is, on every change of the player. Sends `paused` or `resumed` when [playing]
  /// changes, otherwise `position` when the whole second changes: about once per second while it
  /// plays, and after a seek.
  void report(Duration position, Duration duration, bool playing) {
    if (!_current) return;
    _position = position;
    _duration = duration;
    if (playing != _playing) {
      _playing = playing;
      _sentSecond = position.inSeconds;
      _link._send({
        'type': playing ? 'resumed' : 'paused',
        'position_ms': position.inMilliseconds,
      });
    } else if (position.inSeconds != _sentSecond) {
      _sentSecond = position.inSeconds;
      _link._send(_positionMessage());
    }
  }

  /// The tracks of the media, when they or the selection change: sends `tracks` once per change. The
  /// daemon keeps them for the phone, which picks a track by its id.
  void reportTracks(MediaTracks tracks) {
    if (!_current || tracks == _tracks) return;
    _tracks = tracks;
    _link._send(tracks.toJson());
  }

  /// The media cannot be played: sends `error` with a short [code] and the [detail] of the player,
  /// cut to the 500 characters the daemon accepts. Send [stop] with [StopReason.error] after it.
  void reportError(String code, String detail) {
    if (!_current) return;
    _link._send({
      'type': 'error',
      'code': code,
      'detail': detail.length > 500 ? detail.substring(0, 500) : detail,
    });
  }

  /// The media is over: sends `stopped` with the exact [position], so the resume point is exact.
  /// Nothing more is sent for this session afterwards.
  void stop(StopReason reason, Duration position) {
    if (!_current) return;
    _link._session = null;
    _link._send({
      'type': 'stopped',
      'reason': reason.name,
      'position_ms': position.inMilliseconds,
    });
  }

  Map<String, Object?> _startedMessage() => {
    'type': 'started',
    'media_id': media.mediaId,
    'title': media.title,
    'kind': media.kind,
    'duration_ms': _duration.inMilliseconds,
  };

  Map<String, Object?> _positionMessage() => {
    'type': 'position',
    'position_ms': _position.inMilliseconds,
    'duration_ms': _duration.inMilliseconds,
    'playing': _playing,
  };

  /// After a connection: what plays, where it is (`paused` carries the position too), then its tracks.
  void _sendState() {
    _sentSecond = _position.inSeconds;
    _link
      .._send(_startedMessage())
      .._send(
        _playing
            ? _positionMessage()
            : {'type': 'paused', 'position_ms': _position.inMilliseconds},
      );
    if (_tracks case final tracks?) _link._send(tracks.toJson());
  }
}
