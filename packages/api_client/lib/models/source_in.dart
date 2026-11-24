// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'source_in_content.dart';
import 'source_in_kind.dart';

part 'source_in.g.dart';

@JsonSerializable()
class SourceIn {
  const SourceIn({
    required this.kind,
    required this.url,
    required this.name,
    required this.content,
    this.username,
    this.password,
  });

  factory SourceIn.fromJson(Map<String, Object?> json) =>
      _$SourceInFromJson(json);

  final SourceInKind kind;
  final String url;
  final String name;
  final SourceInContent content;
  final String? username;
  final String? password;

  Map<String, Object?> toJson() => _$SourceInToJson(this);
}
