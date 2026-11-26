// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'cast_member.g.dart';

@JsonSerializable()
class CastMember {
  const CastMember({required this.name, required this.character});

  factory CastMember.fromJson(Map<String, Object?> json) =>
      _$CastMemberFromJson(json);

  final String name;
  final String? character;

  Map<String, Object?> toJson() => _$CastMemberToJson(this);
}
