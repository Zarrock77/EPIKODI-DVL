// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'volume.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Volume _$VolumeFromJson(Map<String, dynamic> json) =>
    Volume(level: (json['level'] as num).toInt(), muted: json['muted'] as bool);

Map<String, dynamic> _$VolumeToJson(Volume instance) => <String, dynamic>{
  'level': instance.level,
  'muted': instance.muted,
};
