// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'series_page.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SeriesPage _$SeriesPageFromJson(Map<String, dynamic> json) => SeriesPage(
  items: (json['items'] as List<dynamic>)
      .map((e) => Series.fromJson(e as Map<String, dynamic>))
      .toList(),
  total: (json['total'] as num).toInt(),
  limit: (json['limit'] as num).toInt(),
  offset: (json['offset'] as num).toInt(),
  attribution: json['attribution'] as String?,
);

Map<String, dynamic> _$SeriesPageToJson(SeriesPage instance) =>
    <String, dynamic>{
      'items': instance.items,
      'total': instance.total,
      'limit': instance.limit,
      'offset': instance.offset,
      'attribution': instance.attribution,
    };
