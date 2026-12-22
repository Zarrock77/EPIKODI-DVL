// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'tracks.dart';

part 'playback.g.dart';

@JsonSerializable()
class Playback {
  const Playback({
    this.positionMs = 0,
    this.durationMs = 0,
    this.playing = false,
    this.mediaId,
    this.title,
    this.kind,
    this.tracks,
    this.artwork,
  });

  factory Playback.fromJson(Map<String, Object?> json) =>
      _$PlaybackFromJson(json);

  @JsonKey(name: 'media_id')
  final String? mediaId;
  final String? title;
  final String? kind;
  @JsonKey(name: 'position_ms')
  final int positionMs;
  @JsonKey(name: 'duration_ms')
  final int durationMs;
  final bool playing;
  final Tracks? tracks;
  final String? artwork;

  Map<String, Object?> toJson() => _$PlaybackToJson(this);
}
