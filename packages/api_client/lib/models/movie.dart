// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'progress.dart';

part 'movie.g.dart';

@JsonSerializable()
class Movie {
  const Movie({
    required this.id,
    required this.title,
    required this.year,
    required this.mediaId,
    required this.streamUrl,
    required this.addedAt,
    required this.progress,
    required this.poster,
  });

  factory Movie.fromJson(Map<String, Object?> json) => _$MovieFromJson(json);

  final int id;
  final String title;
  final int? year;
  @JsonKey(name: 'media_id')
  final int mediaId;
  @JsonKey(name: 'stream_url')
  final String streamUrl;
  @JsonKey(name: 'added_at')
  final String addedAt;
  final Progress progress;
  final String? poster;

  Map<String, Object?> toJson() => _$MovieToJson(this);
}
