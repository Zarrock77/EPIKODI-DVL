// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pair_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PairRequest _$PairRequestFromJson(Map<String, dynamic> json) => PairRequest(
  code: json['code'] as String,
  deviceName: json['device_name'] as String,
);

Map<String, dynamic> _$PairRequestToJson(PairRequest instance) =>
    <String, dynamic>{
      'code': instance.code,
      'device_name': instance.deviceName,
    };
