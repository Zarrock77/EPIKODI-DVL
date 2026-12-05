// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'profile_settings_change.g.dart';

/// A partial change: only the keys sent change, and `null` resets a key to its default. An unknown.
/// key is a `422`.
@JsonSerializable()
class ProfileSettingsChange {
  const ProfileSettingsChange({
    this.theme,
    this.subtitleSize,
    this.subtitleColor,
    this.subtitleBackground,
    this.subtitleDelayMs,
  });

  factory ProfileSettingsChange.fromJson(Map<String, Object?> json) =>
      _$ProfileSettingsChangeFromJson(json);

  final String? theme;
  @JsonKey(name: 'subtitle_size')
  final int? subtitleSize;
  @JsonKey(name: 'subtitle_color')
  final String? subtitleColor;
  @JsonKey(name: 'subtitle_background')
  final String? subtitleBackground;
  @JsonKey(name: 'subtitle_delay_ms')
  final int? subtitleDelayMs;

  Map<String, Object?> toJson() => _$ProfileSettingsChangeToJson(this);
}
