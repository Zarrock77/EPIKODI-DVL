// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'external_subtitle_format.dart';

part 'external_subtitle.g.dart';

/// A subtitle file next to a video (#375), streamed by the daemon like the video itself.
@JsonSerializable()
class ExternalSubtitle {
  const ExternalSubtitle({
    required this.id,
    required this.language,
    required this.forced,
    required this.hearingImpaired,
    required this.format,
    required this.fileName,
    required this.url,
  });

  factory ExternalSubtitle.fromJson(Map<String, Object?> json) =>
      _$ExternalSubtitleFromJson(json);

  final int id;
  final String? language;
  final bool forced;
  @JsonKey(name: 'hearing_impaired')
  final bool hearingImpaired;
  final ExternalSubtitleFormat format;
  @JsonKey(name: 'file_name')
  final String fileName;
  final String url;

  Map<String, Object?> toJson() => _$ExternalSubtitleToJson(this);
}
