// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'player_status.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PlayerStatus _$PlayerStatusFromJson(Map<String, dynamic> json) => PlayerStatus(
  connected: json['connected'] as bool,
  state: json['state'] == null
      ? null
      : PositionState.fromJson(json['state'] as Map<String, dynamic>),
);

Map<String, dynamic> _$PlayerStatusToJson(PlayerStatus instance) =>
    <String, dynamic>{'connected': instance.connected, 'state': instance.state};
