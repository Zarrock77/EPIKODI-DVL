// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'season.g.dart';

@JsonSerializable()
class Season {
  const Season({
    required this.id,
    required this.number,
    required this.title,
    required this.overview,
    required this.episodeCount,
    required this.poster,
  });

  factory Season.fromJson(Map<String, Object?> json) => _$SeasonFromJson(json);

  final int id;
  final int number;
  final String? title;
  final String? overview;
  @JsonKey(name: 'episode_count')
  final int episodeCount;
  final String? poster;

  Map<String, Object?> toJson() => _$SeasonToJson(this);
}
