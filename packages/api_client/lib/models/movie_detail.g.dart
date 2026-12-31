// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'movie_detail.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

MovieDetail _$MovieDetailFromJson(Map<String, dynamic> json) => MovieDetail(
  overview: json['overview'] as String?,
  ageRating: (json['age_rating'] as num?)?.toInt(),
  rating: json['rating'] as num?,
  genres: (json['genres'] as List<dynamic>).map((e) => e as String).toList(),
  cast: (json['cast'] as List<dynamic>)
      .map((e) => CastMember.fromJson(e as Map<String, dynamic>))
      .toList(),
  match: json['match'] == null
      ? null
      : MovieDetailMatch.fromJson(json['match'] as String),
  attribution: json['attribution'] as String?,
  posterLarge: json['poster_large'] as String?,
  backdrop: json['backdrop'] as String?,
  id: (json['id'] as num).toInt(),
  title: json['title'] as String,
  year: (json['year'] as num?)?.toInt(),
  mediaId: (json['media_id'] as num).toInt(),
  streamUrl: json['stream_url'] as String,
  addedAt: json['added_at'] as String,
  progress: Progress.fromJson(json['progress'] as Map<String, dynamic>),
  poster: json['poster'] as String?,
  runtimeMs: (json['runtime_ms'] as num?)?.toInt(),
  license: json['license'] as String?,
  author: json['author'] as String?,
  extensionValue: json['extension'] as String?,
);

Map<String, dynamic> _$MovieDetailToJson(MovieDetail instance) =>
    <String, dynamic>{
      'overview': instance.overview,
      'age_rating': instance.ageRating,
      'rating': instance.rating,
      'genres': instance.genres,
      'cast': instance.cast,
      'match': _$MovieDetailMatchEnumMap[instance.match],
      'attribution': instance.attribution,
      'poster_large': instance.posterLarge,
      'backdrop': instance.backdrop,
      'id': instance.id,
      'title': instance.title,
      'year': instance.year,
      'media_id': instance.mediaId,
      'stream_url': instance.streamUrl,
      'added_at': instance.addedAt,
      'progress': instance.progress,
      'poster': instance.poster,
      'runtime_ms': instance.runtimeMs,
      'license': instance.license,
      'author': instance.author,
      'extension': instance.extensionValue,
    };

const _$MovieDetailMatchEnumMap = {
  MovieDetailMatch.auto: 'auto',
  MovieDetailMatch.none: 'none',
  MovieDetailMatch.manual: 'manual',
  MovieDetailMatch.$unknown: r'$unknown',
};
