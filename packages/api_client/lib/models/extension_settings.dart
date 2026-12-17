// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'extension_setting.dart';

part 'extension_settings.g.dart';

@JsonSerializable()
class ExtensionSettings {
  const ExtensionSettings({required this.items});

  factory ExtensionSettings.fromJson(Map<String, Object?> json) =>
      _$ExtensionSettingsFromJson(json);

  final List<ExtensionSetting> items;

  Map<String, Object?> toJson() => _$ExtensionSettingsToJson(this);
}
