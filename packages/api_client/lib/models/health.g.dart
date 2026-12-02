// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'health.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Health _$HealthFromJson(Map<String, dynamic> json) => Health(
  status: json['status'] as String,
  daemonId: json['daemon_id'] as String?,
  apiVersion: (json['api_version'] as num?)?.toInt() ?? 1,
);

Map<String, dynamic> _$HealthToJson(Health instance) => <String, dynamic>{
  'status': instance.status,
  'api_version': instance.apiVersion,
  'daemon_id': instance.daemonId,
};
