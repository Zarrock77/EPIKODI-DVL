// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'widget_block.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

WidgetBlock _$WidgetBlockFromJson(Map<String, dynamic> json) => WidgetBlock(
  type: WidgetBlockType.fromJson(json['type'] as String),
  style: json['style'] == null
      ? null
      : WidgetBlockStyle.fromJson(json['style'] as String),
  text: json['text'] as String?,
  name: json['name'] as String?,
  label: json['label'] as String?,
  url: json['url'] as String?,
  value: json['value'] as String?,
  unit: json['unit'] as String?,
  id: json['id'] as String?,
);

Map<String, dynamic> _$WidgetBlockToJson(WidgetBlock instance) =>
    <String, dynamic>{
      'type': _$WidgetBlockTypeEnumMap[instance.type]!,
      'style': _$WidgetBlockStyleEnumMap[instance.style],
      'text': instance.text,
      'name': instance.name,
      'label': instance.label,
      'url': instance.url,
      'value': instance.value,
      'unit': instance.unit,
      'id': instance.id,
    };

const _$WidgetBlockTypeEnumMap = {
  WidgetBlockType.text: 'text',
  WidgetBlockType.icon: 'icon',
  WidgetBlockType.image: 'image',
  WidgetBlockType.value: 'value',
  WidgetBlockType.action: 'action',
  WidgetBlockType.$unknown: r'$unknown',
};

const _$WidgetBlockStyleEnumMap = {
  WidgetBlockStyle.title: 'title',
  WidgetBlockStyle.body: 'body',
  WidgetBlockStyle.$unknown: r'$unknown',
};
