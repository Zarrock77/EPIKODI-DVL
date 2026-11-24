// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'season.dart';

part 'series_detail.g.dart';

@JsonSerializable()
class SeriesDetail {
  const SeriesDetail({
    required this.id,
    required this.title,
    required this.year,
    required this.seasons,
  });

  factory SeriesDetail.fromJson(Map<String, Object?> json) =>
      _$SeriesDetailFromJson(json);

  final int id;
  final String title;
  final int? year;
  final List<Season> seasons;

  Map<String, Object?> toJson() => _$SeriesDetailToJson(this);
}
