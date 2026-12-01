// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'episode.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Episode _$EpisodeFromJson(Map<String, dynamic> json) => Episode(
  id: (json['id'] as num).toInt(),
  number: (json['number'] as num).toInt(),
  title: json['title'] as String?,
  overview: json['overview'] as String?,
  airDate: json['air_date'] as String?,
  mediaId: (json['media_id'] as num).toInt(),
  streamUrl: json['stream_url'] as String,
  progress: Progress.fromJson(json['progress'] as Map<String, dynamic>),
);

Map<String, dynamic> _$EpisodeToJson(Episode instance) => <String, dynamic>{
  'id': instance.id,
  'number': instance.number,
  'title': instance.title,
  'overview': instance.overview,
  'air_date': instance.airDate,
  'media_id': instance.mediaId,
  'stream_url': instance.streamUrl,
  'progress': instance.progress,
};
