// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'extension_setting.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ExtensionSetting _$ExtensionSettingFromJson(Map<String, dynamic> json) =>
    ExtensionSetting(
      id: json['id'] as String,
      type: ExtensionSettingType.fromJson(json['type'] as String),
      label: json['label'] as String,
      value: json['value'],
      defaultValue: json['default'],
      choices:
          (json['choices'] as List<dynamic>?)
              ?.map((e) => SettingChoice.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      min: json['min'] as num?,
      max: json['max'] as num?,
    );

Map<String, dynamic> _$ExtensionSettingToJson(ExtensionSetting instance) =>
    <String, dynamic>{
      'id': instance.id,
      'type': _$ExtensionSettingTypeEnumMap[instance.type]!,
      'label': instance.label,
      'value': instance.value,
      'default': instance.defaultValue,
      'min': instance.min,
      'max': instance.max,
      'choices': instance.choices,
    };

const _$ExtensionSettingTypeEnumMap = {
  ExtensionSettingType.text: 'text',
  ExtensionSettingType.number: 'number',
  ExtensionSettingType.choice: 'choice',
  ExtensionSettingType.$unknown: r'$unknown',
};
