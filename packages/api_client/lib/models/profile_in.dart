// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'profile_in.g.dart';

/// What the user chooses, on a creation and on a change alike: a change sends both fields, as the.
/// generated clients always do, so a missing field and `null` cannot mean two things.
@JsonSerializable()
class ProfileIn {
  const ProfileIn({required this.name, this.avatar});

  factory ProfileIn.fromJson(Map<String, Object?> json) =>
      _$ProfileInFromJson(json);

  final String name;
  final String? avatar;

  Map<String, Object?> toJson() => _$ProfileInToJson(this);
}
