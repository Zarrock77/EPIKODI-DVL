// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'cast_member.dart';
import 'season.dart';
import 'series_detail_match.dart';

part 'series_detail.g.dart';

@JsonSerializable()
class SeriesDetail {
  const SeriesDetail({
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
    required this.poster,
    required this.seasons,
  });

  factory SeriesDetail.fromJson(Map<String, Object?> json) =>
      _$SeriesDetailFromJson(json);

  final String? overview;
  @JsonKey(name: 'age_rating')
  final int? ageRating;
  final num? rating;
  final List<String> genres;
  final List<CastMember> cast;
  final SeriesDetailMatch? match;
  final String? attribution;
  @JsonKey(name: 'poster_large')
  final String? posterLarge;
  final String? backdrop;
  final int id;
  final String title;
  final int? year;
  final String? poster;
  final List<Season> seasons;

  Map<String, Object?> toJson() => _$SeriesDetailToJson(this);
}
