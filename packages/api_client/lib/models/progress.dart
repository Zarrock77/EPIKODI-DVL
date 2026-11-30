// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'progress.g.dart';

/// Where the active profile is in one media; the default is a media it never played.
@JsonSerializable()
class Progress {
  const Progress({
    this.watched = false,
    this.resumePositionMs,
    this.durationMs,
  });

  factory Progress.fromJson(Map<String, Object?> json) =>
      _$ProgressFromJson(json);

  @JsonKey(name: 'resume_position_ms')
  final int? resumePositionMs;
  @JsonKey(name: 'duration_ms')
  final int? durationMs;
  final bool watched;

  Map<String, Object?> toJson() => _$ProgressToJson(this);
}
