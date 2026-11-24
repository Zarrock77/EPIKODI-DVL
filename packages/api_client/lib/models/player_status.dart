// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'playback.dart';
import 'queue.dart';
import 'volume.dart';

part 'player_status.g.dart';

@JsonSerializable()
class PlayerStatus {
  const PlayerStatus({
    required this.connected,
    required this.state,
    required this.volume,
    required this.queue,
  });

  factory PlayerStatus.fromJson(Map<String, Object?> json) =>
      _$PlayerStatusFromJson(json);

  final bool connected;
  final Playback? state;
  final Volume? volume;
  final Queue queue;

  Map<String, Object?> toJson() => _$PlayerStatusToJson(this);
}
