// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'profile.dart';

part 'profile_list.g.dart';

@JsonSerializable()
class ProfileList {
  const ProfileList({required this.items});

  factory ProfileList.fromJson(Map<String, Object?> json) =>
      _$ProfileListFromJson(json);

  final List<Profile> items;

  Map<String, Object?> toJson() => _$ProfileListToJson(this);
}
