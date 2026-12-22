// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'widget_block_style.dart';
import 'widget_block_type.dart';

part 'widget_block.g.dart';

/// A block of a widget (ADR 0006, section 5): the fields of its `type` are given, the others are not.
@JsonSerializable()
class WidgetBlock {
  const WidgetBlock({
    required this.type,
    this.style,
    this.text,
    this.name,
    this.label,
    this.url,
    this.value,
    this.unit,
    this.id,
  });

  factory WidgetBlock.fromJson(Map<String, Object?> json) =>
      _$WidgetBlockFromJson(json);

  final WidgetBlockType type;
  final WidgetBlockStyle? style;
  final String? text;
  final String? name;
  final String? label;
  final String? url;
  final String? value;
  final String? unit;
  final String? id;

  Map<String, Object?> toJson() => _$WidgetBlockToJson(this);
}
