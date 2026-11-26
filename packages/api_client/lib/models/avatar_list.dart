// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'avatar.dart';

part 'avatar_list.g.dart';

@JsonSerializable()
class AvatarList {
  const AvatarList({required this.items});

  factory AvatarList.fromJson(Map<String, Object?> json) =>
      _$AvatarListFromJson(json);

  final List<Avatar> items;

  Map<String, Object?> toJson() => _$AvatarListToJson(this);
}
