// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'source_out_content.dart';
import 'source_out_kind.dart';

part 'source_out.g.dart';

@JsonSerializable()
class SourceOut {
  const SourceOut({
    required this.id,
    required this.kind,
    required this.url,
    required this.name,
    required this.content,
    required this.lastScanAt,
  });

  factory SourceOut.fromJson(Map<String, Object?> json) =>
      _$SourceOutFromJson(json);

  final String id;
  final SourceOutKind kind;
  final String url;
  final String name;
  final SourceOutContent content;
  @JsonKey(name: 'last_scan_at')
  final String? lastScanAt;

  Map<String, Object?> toJson() => _$SourceOutToJson(this);
}
