// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

@JsonEnum()
enum WidgetBlockType {
  @JsonValue('text')
  text('text'),
  @JsonValue('icon')
  icon('icon'),
  @JsonValue('image')
  image('image'),
  @JsonValue('value')
  value('value'),
  @JsonValue('action')
  action('action'),

  /// Default value for all unparsed values, allows backward compatibility when adding new values on the backend.
  $unknown(null);

  const WidgetBlockType(this.json);

  factory WidgetBlockType.fromJson(String json) =>
      values.firstWhere((e) => e.json == json, orElse: () => $unknown);

  final String? json;

  @override
  String toString() => json?.toString() ?? super.toString();

  /// Returns all defined enum values excluding the $unknown value.
  static List<WidgetBlockType> get $valuesDefined =>
      values.where((value) => value != $unknown).toList();
}
