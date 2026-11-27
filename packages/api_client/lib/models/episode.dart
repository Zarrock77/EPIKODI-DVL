// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'progress.dart';

part 'episode.g.dart';

@JsonSerializable()
class Episode {
  const Episode({
    required this.id,
    required this.number,
    required this.title,
    required this.overview,
    required this.airDate,
    required this.mediaId,
    required this.streamUrl,
    required this.progress,
  });

  factory Episode.fromJson(Map<String, Object?> json) =>
      _$EpisodeFromJson(json);

  final int id;
  final int number;
  final String? title;
  final String? overview;
  @JsonKey(name: 'air_date')
  final String? airDate;
  @JsonKey(name: 'media_id')
  final int mediaId;
  @JsonKey(name: 'stream_url')
  final String streamUrl;
  final Progress progress;

  Map<String, Object?> toJson() => _$EpisodeToJson(this);
}
