// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'series_detail.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SeriesDetail _$SeriesDetailFromJson(Map<String, dynamic> json) => SeriesDetail(
  overview: json['overview'] as String?,
  ageRating: (json['age_rating'] as num?)?.toInt(),
  rating: json['rating'] as num?,
  genres: (json['genres'] as List<dynamic>).map((e) => e as String).toList(),
  cast: (json['cast'] as List<dynamic>)
      .map((e) => CastMember.fromJson(e as Map<String, dynamic>))
      .toList(),
  match: json['match'] == null
      ? null
      : SeriesDetailMatch.fromJson(json['match'] as String),
  attribution: json['attribution'] as String?,
  posterLarge: json['poster_large'] as String?,
  backdrop: json['backdrop'] as String?,
  id: (json['id'] as num).toInt(),
  title: json['title'] as String,
  year: (json['year'] as num?)?.toInt(),
  poster: json['poster'] as String?,
  seasons: (json['seasons'] as List<dynamic>)
      .map((e) => Season.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$SeriesDetailToJson(SeriesDetail instance) =>
    <String, dynamic>{
      'overview': instance.overview,
      'age_rating': instance.ageRating,
      'rating': instance.rating,
      'genres': instance.genres,
      'cast': instance.cast,
      'match': _$SeriesDetailMatchEnumMap[instance.match],
      'attribution': instance.attribution,
      'poster_large': instance.posterLarge,
      'backdrop': instance.backdrop,
      'id': instance.id,
      'title': instance.title,
      'year': instance.year,
      'poster': instance.poster,
      'seasons': instance.seasons,
    };

const _$SeriesDetailMatchEnumMap = {
  SeriesDetailMatch.auto: 'auto',
  SeriesDetailMatch.none: 'none',
  SeriesDetailMatch.manual: 'manual',
  SeriesDetailMatch.$unknown: r'$unknown',
};
