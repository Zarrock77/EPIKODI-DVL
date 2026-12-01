// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'season.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Season _$SeasonFromJson(Map<String, dynamic> json) => Season(
  id: (json['id'] as num).toInt(),
  number: (json['number'] as num).toInt(),
  title: json['title'] as String?,
  overview: json['overview'] as String?,
  episodeCount: (json['episode_count'] as num).toInt(),
  poster: json['poster'] as String?,
);

Map<String, dynamic> _$SeasonToJson(Season instance) => <String, dynamic>{
  'id': instance.id,
  'number': instance.number,
  'title': instance.title,
  'overview': instance.overview,
  'episode_count': instance.episodeCount,
  'poster': instance.poster,
};
