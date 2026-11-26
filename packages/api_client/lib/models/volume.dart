// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'volume.g.dart';

@JsonSerializable()
class Volume {
  const Volume({required this.level, required this.muted});

  factory Volume.fromJson(Map<String, Object?> json) => _$VolumeFromJson(json);

  final int level;
  final bool muted;

  Map<String, Object?> toJson() => _$VolumeToJson(this);
}
