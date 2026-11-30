// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'progress.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Progress _$ProgressFromJson(Map<String, dynamic> json) => Progress(
  watched: json['watched'] as bool? ?? false,
  resumePositionMs: (json['resume_position_ms'] as num?)?.toInt(),
  durationMs: (json['duration_ms'] as num?)?.toInt(),
);

Map<String, dynamic> _$ProgressToJson(Progress instance) => <String, dynamic>{
  'resume_position_ms': instance.resumePositionMs,
  'duration_ms': instance.durationMs,
  'watched': instance.watched,
};
