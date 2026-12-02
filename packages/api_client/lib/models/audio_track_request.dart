// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'audio_track_request.g.dart';

@JsonSerializable()
class AudioTrackRequest {
  const AudioTrackRequest({required this.id});

  factory AudioTrackRequest.fromJson(Map<String, Object?> json) =>
      _$AudioTrackRequestFromJson(json);

  final String id;

  Map<String, Object?> toJson() => _$AudioTrackRequestToJson(this);
}
