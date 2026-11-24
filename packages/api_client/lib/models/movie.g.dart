// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'movie.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Movie _$MovieFromJson(Map<String, dynamic> json) => Movie(
  id: (json['id'] as num).toInt(),
  title: json['title'] as String,
  year: (json['year'] as num?)?.toInt(),
  mediaId: (json['media_id'] as num).toInt(),
  streamUrl: json['stream_url'] as String,
  addedAt: json['added_at'] as String,
  progress: Progress.fromJson(json['progress'] as Map<String, dynamic>),
  poster: json['poster'] as String?,
);

Map<String, dynamic> _$MovieToJson(Movie instance) => <String, dynamic>{
  'id': instance.id,
  'title': instance.title,
  'year': instance.year,
  'media_id': instance.mediaId,
  'stream_url': instance.streamUrl,
  'added_at': instance.addedAt,
  'progress': instance.progress,
  'poster': instance.poster,
};
