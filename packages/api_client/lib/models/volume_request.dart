// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'volume_request.g.dart';

@JsonSerializable()
class VolumeRequest {
  const VolumeRequest({this.level, this.delta, this.muted});

  factory VolumeRequest.fromJson(Map<String, Object?> json) =>
      _$VolumeRequestFromJson(json);

  final int? level;
  final int? delta;
  final bool? muted;

  Map<String, Object?> toJson() => _$VolumeRequestToJson(this);
}
