// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'profile_in.g.dart';

/// What the user chooses, on a creation and on a change alike: a change sends every field, as the.
/// generated clients always do, so a missing field and `null` cannot mean two things. The one.
/// exception is `pin`, which cannot be read back: `null` keeps the code a child profile has.
@JsonSerializable()
class ProfileIn {
  const ProfileIn({
    required this.name,
    this.isChild = false,
    this.avatar,
    this.maxAgeRating,
    this.pin,
  });

  factory ProfileIn.fromJson(Map<String, Object?> json) =>
      _$ProfileInFromJson(json);

  final String name;
  final String? avatar;
  @JsonKey(name: 'is_child')
  final bool isChild;
  @JsonKey(name: 'max_age_rating')
  final int? maxAgeRating;
  final String? pin;

  Map<String, Object?> toJson() => _$ProfileInToJson(this);
}
