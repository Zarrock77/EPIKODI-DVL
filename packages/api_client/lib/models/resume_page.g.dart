// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'resume_page.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ResumePage _$ResumePageFromJson(Map<String, dynamic> json) => ResumePage(
  items: (json['items'] as List<dynamic>)
      .map((e) => ResumeItem.fromJson(e as Map<String, dynamic>))
      .toList(),
  total: (json['total'] as num).toInt(),
  limit: (json['limit'] as num).toInt(),
  offset: (json['offset'] as num).toInt(),
  attribution: json['attribution'] as String?,
);

Map<String, dynamic> _$ResumePageToJson(ResumePage instance) =>
    <String, dynamic>{
      'items': instance.items,
      'total': instance.total,
      'limit': instance.limit,
      'offset': instance.offset,
      'attribution': instance.attribution,
    };
