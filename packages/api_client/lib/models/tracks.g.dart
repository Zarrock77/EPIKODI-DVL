// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'tracks.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Tracks _$TracksFromJson(Map<String, dynamic> json) => Tracks(
  audioId: json['audio_id'] as String?,
  subtitleId: json['subtitle_id'] as String?,
  audio:
      (json['audio'] as List<dynamic>?)
          ?.map((e) => Track.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  subtitles:
      (json['subtitles'] as List<dynamic>?)
          ?.map((e) => Track.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
);

Map<String, dynamic> _$TracksToJson(Tracks instance) => <String, dynamic>{
  'audio': instance.audio,
  'subtitles': instance.subtitles,
  'audio_id': instance.audioId,
  'subtitle_id': instance.subtitleId,
};
