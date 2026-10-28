// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'paired.g.dart';

@JsonSerializable()
class Paired {
  const Paired({required this.deviceId, required this.token});

  factory Paired.fromJson(Map<String, Object?> json) => _$PairedFromJson(json);

  @JsonKey(name: 'device_id')
  final String deviceId;
  final String token;

  Map<String, Object?> toJson() => _$PairedToJson(this);
}
