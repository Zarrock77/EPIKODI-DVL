// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'cast_member.dart';
import 'movie_detail_match.dart';
import 'progress.dart';

part 'movie_detail.g.dart';

@JsonSerializable()
class MovieDetail {
  const MovieDetail({
    required this.overview,
    required this.ageRating,
    required this.rating,
    required this.genres,
    required this.cast,
    required this.match,
    required this.attribution,
    required this.posterLarge,
    required this.backdrop,
    required this.id,
    required this.title,
    required this.year,
    required this.mediaId,
    required this.streamUrl,
    required this.addedAt,
    required this.progress,
    required this.poster,
    required this.runtimeMs,
  });

  factory MovieDetail.fromJson(Map<String, Object?> json) =>
      _$MovieDetailFromJson(json);

  final String? overview;
  @JsonKey(name: 'age_rating')
  final int? ageRating;
  final num? rating;
  final List<String> genres;
  final List<CastMember> cast;
  final MovieDetailMatch? match;
  final String? attribution;
  @JsonKey(name: 'poster_large')
  final String? posterLarge;
  final String? backdrop;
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
  @JsonKey(name: 'runtime_ms')
  final int? runtimeMs;

  Map<String, Object?> toJson() => _$MovieDetailToJson(this);
}
