// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'extension_out.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ExtensionOut _$ExtensionOutFromJson(Map<String, dynamic> json) => ExtensionOut(
  id: json['id'] as String,
  name: json['name'] as String,
  version: json['version'] as String,
  type: json['type'] as String,
  state: ExtensionOutState.fromJson(json['state'] as String),
  permissions: (json['permissions'] as List<dynamic>)
      .map((e) => e as String)
      .toList(),
  failure: json['failure'] == null
      ? null
      : ExtensionFailure.fromJson(json['failure'] as Map<String, dynamic>),
);

Map<String, dynamic> _$ExtensionOutToJson(ExtensionOut instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'version': instance.version,
      'type': instance.type,
      'state': _$ExtensionOutStateEnumMap[instance.state]!,
      'permissions': instance.permissions,
      'failure': instance.failure,
    };

const _$ExtensionOutStateEnumMap = {
  ExtensionOutState.installed: 'installed',
  ExtensionOutState.running: 'running',
  ExtensionOutState.stopped: 'stopped',
  ExtensionOutState.failed: 'failed',
  ExtensionOutState.$unknown: r'$unknown',
};
