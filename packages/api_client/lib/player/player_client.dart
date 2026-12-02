// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/audio_track_request.dart';
import '../models/play_request.dart';
import '../models/player_status.dart';
import '../models/seek_request.dart';
import '../models/sent.dart';
import '../models/subtitles_request.dart';
import '../models/volume_request.dart';

part 'player_client.g.dart';

@RestApi()
abstract class PlayerClient {
  factory PlayerClient(Dio dio, {String? baseUrl}) = _PlayerClient;

  /// Play
  @POST('/player/play')
  Future<Sent> play({@Body() required PlayRequest body});

  /// Pause
  @POST('/player/pause')
  Future<Sent> pause();

  /// Resume
  @POST('/player/resume')
  Future<Sent> resume();

  /// Stop
  @POST('/player/stop')
  Future<Sent> stop();

  /// Seek
  @POST('/player/seek')
  Future<Sent> seek({@Body() required SeekRequest body});

  /// Set Volume
  @POST('/player/volume')
  Future<Sent> setVolume({@Body() required VolumeRequest body});

  /// Select Audio Track
  @POST('/player/audio-track')
  Future<Sent> selectAudioTrack({@Body() required AudioTrackRequest body});

  /// Select Subtitles
  @POST('/player/subtitles')
  Future<Sent> selectSubtitles({@Body() required SubtitlesRequest body});

  /// Player Status
  @GET('/player')
  Future<PlayerStatus> playerStatus();
}
