// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'extension_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ExtensionSettings _$ExtensionSettingsFromJson(Map<String, dynamic> json) =>
    ExtensionSettings(
      items: (json['items'] as List<dynamic>)
          .map((e) => ExtensionSetting.fromJson(e as Map<String, dynamic>))
          .toList(),
    );

Map<String, dynamic> _$ExtensionSettingsToJson(ExtensionSettings instance) =>
    <String, dynamic>{'items': instance.items};
