// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'series_detail.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SeriesDetail _$SeriesDetailFromJson(Map<String, dynamic> json) => SeriesDetail(
  id: (json['id'] as num).toInt(),
  title: json['title'] as String,
  year: (json['year'] as num?)?.toInt(),
  seasons: (json['seasons'] as List<dynamic>)
      .map((e) => Season.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$SeriesDetailToJson(SeriesDetail instance) =>
    <String, dynamic>{
      'id': instance.id,
      'title': instance.title,
      'year': instance.year,
      'seasons': instance.seasons,
    };
