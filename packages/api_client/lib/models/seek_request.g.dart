// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'seek_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SeekRequest _$SeekRequestFromJson(Map<String, dynamic> json) => SeekRequest(
  positionMs: (json['position_ms'] as num?)?.toInt(),
  deltaMs: (json['delta_ms'] as num?)?.toInt(),
);

Map<String, dynamic> _$SeekRequestToJson(SeekRequest instance) =>
    <String, dynamic>{
      'position_ms': instance.positionMs,
      'delta_ms': instance.deltaMs,
    };
