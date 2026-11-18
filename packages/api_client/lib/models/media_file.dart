// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'media_file.g.dart';

@JsonSerializable()
class MediaFile {
  const MediaFile({
    required this.mediaId,
    required this.path,
    required this.streamUrl,
    required this.toReview,
  });

  factory MediaFile.fromJson(Map<String, Object?> json) =>
      _$MediaFileFromJson(json);

  @JsonKey(name: 'media_id')
  final int mediaId;
  final String path;
  @JsonKey(name: 'stream_url')
  final String streamUrl;
  @JsonKey(name: 'to_review')
  final bool toReview;

  Map<String, Object?> toJson() => _$MediaFileToJson(this);
}
