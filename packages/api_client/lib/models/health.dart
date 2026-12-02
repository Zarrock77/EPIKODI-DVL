// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'health.g.dart';

@JsonSerializable()
class Health {
  const Health({required this.status, this.daemonId, this.apiVersion = 1});

  factory Health.fromJson(Map<String, Object?> json) => _$HealthFromJson(json);

  final String status;
  @JsonKey(name: 'api_version')
  final int apiVersion;
  @JsonKey(name: 'daemon_id')
  final String? daemonId;

  Map<String, Object?> toJson() => _$HealthToJson(this);
}
