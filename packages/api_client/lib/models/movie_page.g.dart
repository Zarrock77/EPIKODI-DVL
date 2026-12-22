// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'movie_page.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

MoviePage _$MoviePageFromJson(Map<String, dynamic> json) => MoviePage(
  items: (json['items'] as List<dynamic>)
      .map((e) => Movie.fromJson(e as Map<String, dynamic>))
      .toList(),
  total: (json['total'] as num).toInt(),
  limit: (json['limit'] as num).toInt(),
  offset: (json['offset'] as num).toInt(),
  attribution: json['attribution'] as String?,
);

Map<String, dynamic> _$MoviePageToJson(MoviePage instance) => <String, dynamic>{
  'items': instance.items,
  'total': instance.total,
  'limit': instance.limit,
  'offset': instance.offset,
  'attribution': instance.attribution,
};
