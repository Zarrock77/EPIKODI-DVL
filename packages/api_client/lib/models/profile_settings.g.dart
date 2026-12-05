// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'profile_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ProfileSettings _$ProfileSettingsFromJson(Map<String, dynamic> json) =>
    ProfileSettings(
      theme: json['theme'] as String? ?? 'veillee',
      subtitleSize: (json['subtitle_size'] as num?)?.toInt() ?? 100,
      subtitleColor: json['subtitle_color'] as String? ?? '#FFFFFF',
      subtitleBackground: json['subtitle_background'] as String? ?? '#000000C7',
      subtitleDelayMs: (json['subtitle_delay_ms'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$ProfileSettingsToJson(ProfileSettings instance) =>
    <String, dynamic>{
      'theme': instance.theme,
      'subtitle_size': instance.subtitleSize,
      'subtitle_color': instance.subtitleColor,
      'subtitle_background': instance.subtitleBackground,
      'subtitle_delay_ms': instance.subtitleDelayMs,
    };
