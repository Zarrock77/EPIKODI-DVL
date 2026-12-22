// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'progress.dart';
import 'resume_item_kind.dart';

part 'resume_item.g.dart';

/// A movie or an episode the active profile stopped in the middle of.
@JsonSerializable()
class ResumeItem {
  const ResumeItem({
    required this.kind,
    required this.id,
    required this.title,
    required this.year,
    required this.seriesId,
    required this.seasonNumber,
    required this.episodeNumber,
    required this.episodeTitle,
    required this.mediaId,
    required this.streamUrl,
    required this.progress,
    required this.updatedAt,
    required this.poster,
  });

  factory ResumeItem.fromJson(Map<String, Object?> json) =>
      _$ResumeItemFromJson(json);

  final ResumeItemKind kind;
  final int id;
  final String title;
  final int? year;
  @JsonKey(name: 'series_id')
  final int? seriesId;
  @JsonKey(name: 'season_number')
  final int? seasonNumber;
  @JsonKey(name: 'episode_number')
  final int? episodeNumber;
  @JsonKey(name: 'episode_title')
  final String? episodeTitle;
  @JsonKey(name: 'media_id')
  final int mediaId;
  @JsonKey(name: 'stream_url')
  final String streamUrl;
  final Progress progress;
  @JsonKey(name: 'updated_at')
  final String updatedAt;
  final String? poster;

  Map<String, Object?> toJson() => _$ResumeItemToJson(this);
}
