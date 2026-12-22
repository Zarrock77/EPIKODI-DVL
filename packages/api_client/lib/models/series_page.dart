// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'series.dart';

part 'series_page.g.dart';

@JsonSerializable()
class SeriesPage {
  const SeriesPage({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
    required this.attribution,
  });

  factory SeriesPage.fromJson(Map<String, Object?> json) =>
      _$SeriesPageFromJson(json);

  final List<Series> items;
  final int total;
  final int limit;
  final int offset;
  final String? attribution;

  Map<String, Object?> toJson() => _$SeriesPageToJson(this);
}
