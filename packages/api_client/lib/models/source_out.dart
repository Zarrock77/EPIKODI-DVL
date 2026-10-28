// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'source_out.g.dart';

@JsonSerializable()
class SourceOut {
  const SourceOut({required this.id, required this.url});

  factory SourceOut.fromJson(Map<String, Object?> json) =>
      _$SourceOutFromJson(json);

  final String id;
  final String url;

  Map<String, Object?> toJson() => _$SourceOutToJson(this);
}
