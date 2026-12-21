// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'extension_setting_type.dart';
import 'setting_choice.dart';

part 'extension_setting.g.dart';

/// A setting the manifest declares, with the value the extension receives.
@JsonSerializable()
class ExtensionSetting {
  const ExtensionSetting({
    required this.id,
    required this.type,
    required this.label,
    required this.value,
    required this.defaultValue,
    this.choices = const [],
    this.min,
    this.max,
  });

  factory ExtensionSetting.fromJson(Map<String, Object?> json) =>
      _$ExtensionSettingFromJson(json);

  final String id;
  final ExtensionSettingType type;
  final String label;
  final dynamic value;

  /// The name has been replaced because it contains a keyword. Original name: `default`.
  /// The name has been replaced because it contains a keyword. Original name: `default`.
  @JsonKey(name: 'default')
  final dynamic defaultValue;
  final num? min;
  final num? max;
  final List<SettingChoice> choices;

  Map<String, Object?> toJson() => _$ExtensionSettingToJson(this);
}
