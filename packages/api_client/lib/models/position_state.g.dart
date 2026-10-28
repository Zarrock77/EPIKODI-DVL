// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'position_state.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PositionState _$PositionStateFromJson(Map<String, dynamic> json) =>
    PositionState(
      positionMs: (json['position_ms'] as num).toInt(),
      durationMs: (json['duration_ms'] as num).toInt(),
      playing: json['playing'] as bool,
    );

Map<String, dynamic> _$PositionStateToJson(PositionState instance) =>
    <String, dynamic>{
      'position_ms': instance.positionMs,
      'duration_ms': instance.durationMs,
      'playing': instance.playing,
    };
