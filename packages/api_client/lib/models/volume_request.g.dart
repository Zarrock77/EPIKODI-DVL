// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'volume_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

VolumeRequest _$VolumeRequestFromJson(Map<String, dynamic> json) =>
    VolumeRequest(
      level: (json['level'] as num?)?.toInt(),
      delta: (json['delta'] as num?)?.toInt(),
      muted: json['muted'] as bool?,
    );

Map<String, dynamic> _$VolumeRequestToJson(VolumeRequest instance) =>
    <String, dynamic>{
      'level': instance.level,
      'delta': instance.delta,
      'muted': instance.muted,
    };
