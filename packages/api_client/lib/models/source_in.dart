// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'source_in.g.dart';

@JsonSerializable()
class SourceIn {
  const SourceIn({required this.url, this.username, this.password});

  factory SourceIn.fromJson(Map<String, Object?> json) =>
      _$SourceInFromJson(json);

  final String url;
  final String? username;
  final String? password;

  Map<String, Object?> toJson() => _$SourceInToJson(this);
}
