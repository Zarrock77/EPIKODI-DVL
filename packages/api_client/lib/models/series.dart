// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'series.g.dart';

@JsonSerializable()
class Series {
  const Series({
    required this.id,
    required this.title,
    required this.year,
    required this.seasonCount,
    required this.episodeCount,
    required this.addedAt,
    required this.poster,
  });

  factory Series.fromJson(Map<String, Object?> json) => _$SeriesFromJson(json);

  final int id;
  final String title;
  final int? year;
  @JsonKey(name: 'season_count')
  final int seasonCount;
  @JsonKey(name: 'episode_count')
  final int episodeCount;
  @JsonKey(name: 'added_at')
  final String addedAt;
  final String? poster;

  Map<String, Object?> toJson() => _$SeriesToJson(this);
}
