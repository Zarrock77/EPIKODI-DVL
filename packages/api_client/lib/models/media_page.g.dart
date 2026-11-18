// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'media_page.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

MediaPage _$MediaPageFromJson(Map<String, dynamic> json) => MediaPage(
  items: (json['items'] as List<dynamic>)
      .map((e) => MediaFile.fromJson(e as Map<String, dynamic>))
      .toList(),
  total: (json['total'] as num).toInt(),
  limit: (json['limit'] as num).toInt(),
  offset: (json['offset'] as num).toInt(),
);

Map<String, dynamic> _$MediaPageToJson(MediaPage instance) => <String, dynamic>{
  'items': instance.items,
  'total': instance.total,
  'limit': instance.limit,
  'offset': instance.offset,
};
