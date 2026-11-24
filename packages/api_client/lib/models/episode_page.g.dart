// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'episode_page.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

EpisodePage _$EpisodePageFromJson(Map<String, dynamic> json) => EpisodePage(
  items: (json['items'] as List<dynamic>)
      .map((e) => Episode.fromJson(e as Map<String, dynamic>))
      .toList(),
  total: (json['total'] as num).toInt(),
  limit: (json['limit'] as num).toInt(),
  offset: (json['offset'] as num).toInt(),
  attribution: json['attribution'] as String?,
);

Map<String, dynamic> _$EpisodePageToJson(EpisodePage instance) =>
    <String, dynamic>{
      'items': instance.items,
      'total': instance.total,
      'limit': instance.limit,
      'offset': instance.offset,
      'attribution': instance.attribution,
    };
