// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'track.dart';

part 'tracks.g.dart';

@JsonSerializable()
class Tracks {
  const Tracks({
    this.audioId,
    this.subtitleId,
    this.audio = const [],
    this.subtitles = const [],
  });

  factory Tracks.fromJson(Map<String, Object?> json) => _$TracksFromJson(json);

  final List<Track> audio;
  final List<Track> subtitles;
  @JsonKey(name: 'audio_id')
  final String? audioId;
  @JsonKey(name: 'subtitle_id')
  final String? subtitleId;

  Map<String, Object?> toJson() => _$TracksToJson(this);
}
