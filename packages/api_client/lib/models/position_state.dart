// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'position_state.g.dart';

@JsonSerializable()
class PositionState {
  const PositionState({
    required this.positionMs,
    required this.durationMs,
    required this.playing,
  });

  factory PositionState.fromJson(Map<String, Object?> json) =>
      _$PositionStateFromJson(json);

  @JsonKey(name: 'position_ms')
  final int positionMs;
  @JsonKey(name: 'duration_ms')
  final int durationMs;
  final bool playing;

  Map<String, Object?> toJson() => _$PositionStateToJson(this);
}
