// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'player_status.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PlayerStatus _$PlayerStatusFromJson(Map<String, dynamic> json) => PlayerStatus(
  connected: json['connected'] as bool,
  state: json['state'] == null
      ? null
      : Playback.fromJson(json['state'] as Map<String, dynamic>),
  volume: json['volume'] == null
      ? null
      : Volume.fromJson(json['volume'] as Map<String, dynamic>),
  queue: json['queue'] == null
      ? null
      : Queue.fromJson(json['queue'] as Map<String, dynamic>),
);

Map<String, dynamic> _$PlayerStatusToJson(PlayerStatus instance) =>
    <String, dynamic>{
      'connected': instance.connected,
      'state': instance.state,
      'volume': instance.volume,
      'queue': instance.queue,
    };
