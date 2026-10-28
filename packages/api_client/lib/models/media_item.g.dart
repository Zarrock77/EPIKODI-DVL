// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'media_item.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

MediaItem _$MediaItemFromJson(Map<String, dynamic> json) => MediaItem(
  path: json['path'] as String,
  size: (json['size'] as num).toInt(),
  kind: json['kind'] as String,
  title: json['title'] as String,
  metadata: json['metadata'] == null
      ? null
      : Metadata.fromJson(json['metadata'] as Map<String, dynamic>),
  year: (json['year'] as num?)?.toInt(),
  season: (json['season'] as num?)?.toInt(),
  episode: (json['episode'] as num?)?.toInt(),
);

Map<String, dynamic> _$MediaItemToJson(MediaItem instance) => <String, dynamic>{
  'path': instance.path,
  'size': instance.size,
  'kind': instance.kind,
  'title': instance.title,
  'year': instance.year,
  'season': instance.season,
  'episode': instance.episode,
  'metadata': instance.metadata,
};
