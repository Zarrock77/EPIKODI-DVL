// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'media_file.dart';

part 'media_page.g.dart';

@JsonSerializable()
class MediaPage {
  const MediaPage({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
  });

  factory MediaPage.fromJson(Map<String, Object?> json) =>
      _$MediaPageFromJson(json);

  final List<MediaFile> items;
  final int total;
  final int limit;
  final int offset;

  Map<String, Object?> toJson() => _$MediaPageToJson(this);
}
