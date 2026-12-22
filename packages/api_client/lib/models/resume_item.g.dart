// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'resume_item.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ResumeItem _$ResumeItemFromJson(Map<String, dynamic> json) => ResumeItem(
  kind: ResumeItemKind.fromJson(json['kind'] as String),
  id: (json['id'] as num).toInt(),
  title: json['title'] as String,
  year: (json['year'] as num?)?.toInt(),
  seriesId: (json['series_id'] as num?)?.toInt(),
  seasonNumber: (json['season_number'] as num?)?.toInt(),
  episodeNumber: (json['episode_number'] as num?)?.toInt(),
  episodeTitle: json['episode_title'] as String?,
  mediaId: (json['media_id'] as num).toInt(),
  streamUrl: json['stream_url'] as String,
  progress: Progress.fromJson(json['progress'] as Map<String, dynamic>),
  updatedAt: json['updated_at'] as String,
  poster: json['poster'] as String?,
);

Map<String, dynamic> _$ResumeItemToJson(ResumeItem instance) =>
    <String, dynamic>{
      'kind': _$ResumeItemKindEnumMap[instance.kind]!,
      'id': instance.id,
      'title': instance.title,
      'year': instance.year,
      'series_id': instance.seriesId,
      'season_number': instance.seasonNumber,
      'episode_number': instance.episodeNumber,
      'episode_title': instance.episodeTitle,
      'media_id': instance.mediaId,
      'stream_url': instance.streamUrl,
      'progress': instance.progress,
      'updated_at': instance.updatedAt,
      'poster': instance.poster,
    };

const _$ResumeItemKindEnumMap = {
  ResumeItemKind.movie: 'movie',
  ResumeItemKind.episode: 'episode',
  ResumeItemKind.$unknown: r'$unknown',
};
