// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'metadata.g.dart';

@JsonSerializable()
class Metadata {
  const Metadata({
    required this.tmdbId,
    required this.title,
    required this.year,
    required this.overview,
    required this.rating,
    required this.posterUrl,
  });

  factory Metadata.fromJson(Map<String, Object?> json) =>
      _$MetadataFromJson(json);

  @JsonKey(name: 'tmdb_id')
  final int tmdbId;
  final String? title;
  final int? year;
  final String overview;
  final num? rating;
  @JsonKey(name: 'poster_url')
  final String? posterUrl;

  Map<String, Object?> toJson() => _$MetadataToJson(this);
}
