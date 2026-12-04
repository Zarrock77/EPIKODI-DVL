// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'profile_settings_change.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ProfileSettingsChange _$ProfileSettingsChangeFromJson(
  Map<String, dynamic> json,
) => ProfileSettingsChange(
  theme: json['theme'] as String?,
  subtitleSize: (json['subtitle_size'] as num?)?.toInt(),
  subtitleColor: json['subtitle_color'] as String?,
  subtitleBackground: json['subtitle_background'] as String?,
  subtitleDelayMs: (json['subtitle_delay_ms'] as num?)?.toInt(),
);

Map<String, dynamic> _$ProfileSettingsChangeToJson(
  ProfileSettingsChange instance,
) => <String, dynamic>{
  'theme': instance.theme,
  'subtitle_size': instance.subtitleSize,
  'subtitle_color': instance.subtitleColor,
  'subtitle_background': instance.subtitleBackground,
  'subtitle_delay_ms': instance.subtitleDelayMs,
};
