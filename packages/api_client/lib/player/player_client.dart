// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/play_request.dart';
import '../models/player_status.dart';
import '../models/sent.dart';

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

  /// Player Status
  @GET('/player')
  Future<PlayerStatus> playerStatus();
}
