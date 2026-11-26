// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'avatar.g.dart';

@JsonSerializable()
class Avatar {
  const Avatar({required this.name, required this.label, required this.url});

  factory Avatar.fromJson(Map<String, Object?> json) => _$AvatarFromJson(json);

  final String name;
  final String label;
  final String url;

  Map<String, Object?> toJson() => _$AvatarToJson(this);
}
