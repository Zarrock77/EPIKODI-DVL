// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'track.g.dart';

@JsonSerializable()
class Track {
  const Track({required this.id, this.language, this.title});

  factory Track.fromJson(Map<String, Object?> json) => _$TrackFromJson(json);

  final String id;
  final String? language;
  final String? title;

  Map<String, Object?> toJson() => _$TrackToJson(this);
}
