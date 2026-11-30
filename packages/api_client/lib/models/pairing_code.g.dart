// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pairing_code.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PairingCode _$PairingCodeFromJson(Map<String, dynamic> json) => PairingCode(
  code: json['code'] as String,
  expiresIn: (json['expires_in'] as num).toInt(),
  pairingUri: json['pairing_uri'] as String?,
);

Map<String, dynamic> _$PairingCodeToJson(PairingCode instance) =>
    <String, dynamic>{
      'code': instance.code,
      'expires_in': instance.expiresIn,
      'pairing_uri': instance.pairingUri,
    };
