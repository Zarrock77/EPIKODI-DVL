// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'subtitles_request.g.dart';

@JsonSerializable()
class SubtitlesRequest {
  const SubtitlesRequest({required this.id});

  factory SubtitlesRequest.fromJson(Map<String, Object?> json) =>
      _$SubtitlesRequestFromJson(json);

  final String? id;

  Map<String, Object?> toJson() => _$SubtitlesRequestToJson(this);
}
