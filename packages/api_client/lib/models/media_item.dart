// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'metadata.dart';

part 'media_item.g.dart';

@JsonSerializable()
class MediaItem {
  const MediaItem({
    required this.path,
    required this.size,
    required this.kind,
    required this.title,
    required this.metadata,
    this.year,
    this.season,
    this.episode,
  });

  factory MediaItem.fromJson(Map<String, Object?> json) =>
      _$MediaItemFromJson(json);

  final String path;
  final int size;
  final String kind;
  final String title;
  final int? year;
  final int? season;
  final int? episode;
  final Metadata? metadata;

  Map<String, Object?> toJson() => _$MediaItemToJson(this);
}
