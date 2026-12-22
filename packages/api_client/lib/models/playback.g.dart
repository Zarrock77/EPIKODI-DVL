// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'playback.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Playback _$PlaybackFromJson(Map<String, dynamic> json) => Playback(
  positionMs: (json['position_ms'] as num?)?.toInt() ?? 0,
  durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
  playing: json['playing'] as bool? ?? false,
  mediaId: json['media_id'] as String?,
  title: json['title'] as String?,
  kind: json['kind'] as String?,
  tracks: json['tracks'] == null
      ? null
      : Tracks.fromJson(json['tracks'] as Map<String, dynamic>),
  artwork: json['artwork'] as String?,
);

Map<String, dynamic> _$PlaybackToJson(Playback instance) => <String, dynamic>{
  'media_id': instance.mediaId,
  'title': instance.title,
  'kind': instance.kind,
  'position_ms': instance.positionMs,
  'duration_ms': instance.durationMs,
  'playing': instance.playing,
  'tracks': instance.tracks,
  'artwork': instance.artwork,
};
