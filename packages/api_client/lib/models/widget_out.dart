// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'widget_block.dart';

part 'widget_out.g.dart';

@JsonSerializable()
class WidgetOut {
  const WidgetOut({
    required this.extensionId,
    required this.name,
    required this.blocks,
    required this.updatedAt,
    required this.stale,
  });

  factory WidgetOut.fromJson(Map<String, Object?> json) =>
      _$WidgetOutFromJson(json);

  @JsonKey(name: 'extension_id')
  final String extensionId;
  final String name;
  final List<WidgetBlock> blocks;
  @JsonKey(name: 'updated_at')
  final DateTime updatedAt;
  final bool stale;

  Map<String, Object?> toJson() => _$WidgetOutToJson(this);
}
