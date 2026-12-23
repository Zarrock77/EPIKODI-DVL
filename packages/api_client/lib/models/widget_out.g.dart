// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'widget_out.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

WidgetOut _$WidgetOutFromJson(Map<String, dynamic> json) => WidgetOut(
  extensionId: json['extension_id'] as String,
  name: json['name'] as String,
  blocks: (json['blocks'] as List<dynamic>)
      .map((e) => WidgetBlock.fromJson(e as Map<String, dynamic>))
      .toList(),
  updatedAt: DateTime.parse(json['updated_at'] as String),
  stale: json['stale'] as bool,
);

Map<String, dynamic> _$WidgetOutToJson(WidgetOut instance) => <String, dynamic>{
  'extension_id': instance.extensionId,
  'name': instance.name,
  'blocks': instance.blocks,
  'updated_at': instance.updatedAt.toIso8601String(),
  'stale': instance.stale,
};
