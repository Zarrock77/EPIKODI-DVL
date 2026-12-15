// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'profile.g.dart';

@JsonSerializable()
class Profile {
  const Profile({
    required this.id,
    required this.name,
    required this.avatar,
    required this.avatarUrl,
    required this.createdAt,
    this.maxAgeRating,
    this.isChild = false,
  });

  factory Profile.fromJson(Map<String, Object?> json) =>
      _$ProfileFromJson(json);

  final int id;
  final String name;
  final String? avatar;
  @JsonKey(name: 'avatar_url')
  final String? avatarUrl;
  @JsonKey(name: 'created_at')
  final String createdAt;
  @JsonKey(name: 'is_child')
  final bool isChild;
  @JsonKey(name: 'max_age_rating')
  final int? maxAgeRating;

  Map<String, Object?> toJson() => _$ProfileToJson(this);
}
