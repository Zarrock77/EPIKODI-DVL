// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'seek_request.g.dart';

@JsonSerializable()
class SeekRequest {
  const SeekRequest({this.positionMs, this.deltaMs});

  factory SeekRequest.fromJson(Map<String, Object?> json) =>
      _$SeekRequestFromJson(json);

  @JsonKey(name: 'position_ms')
  final int? positionMs;
  @JsonKey(name: 'delta_ms')
  final int? deltaMs;

  Map<String, Object?> toJson() => _$SeekRequestToJson(this);
}
