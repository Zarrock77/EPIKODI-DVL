// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'series.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Series _$SeriesFromJson(Map<String, dynamic> json) => Series(
  id: (json['id'] as num).toInt(),
  title: json['title'] as String,
  year: (json['year'] as num?)?.toInt(),
  seasonCount: (json['season_count'] as num).toInt(),
  episodeCount: (json['episode_count'] as num).toInt(),
  addedAt: json['added_at'] as String,
  poster: json['poster'] as String?,
);

Map<String, dynamic> _$SeriesToJson(Series instance) => <String, dynamic>{
  'id': instance.id,
  'title': instance.title,
  'year': instance.year,
  'season_count': instance.seasonCount,
  'episode_count': instance.episodeCount,
  'added_at': instance.addedAt,
  'poster': instance.poster,
};
