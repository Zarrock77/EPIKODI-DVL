// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'profile_settings.g.dart';

/// The settings of a profile: a closed list, each key with its default. Adding a key is an.
/// additive change (ADR 0003, section 5).
@JsonSerializable()
class ProfileSettings {
  const ProfileSettings({
    this.theme = 'veillee',
    this.subtitleSize = 100,
    this.subtitleColor = '#FFFFFF',
    this.subtitleBackground = '#000000C7',
    this.subtitleDelayMs = 0,
  });

  factory ProfileSettings.fromJson(Map<String, Object?> json) =>
      _$ProfileSettingsFromJson(json);

  final String theme;
  @JsonKey(name: 'subtitle_size')
  final int subtitleSize;
  @JsonKey(name: 'subtitle_color')
  final String subtitleColor;
  @JsonKey(name: 'subtitle_background')
  final String subtitleBackground;
  @JsonKey(name: 'subtitle_delay_ms')
  final int subtitleDelayMs;

  Map<String, Object?> toJson() => _$ProfileSettingsToJson(this);
}
