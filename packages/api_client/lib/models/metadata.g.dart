// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'metadata.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Metadata _$MetadataFromJson(Map<String, dynamic> json) => Metadata(
  tmdbId: (json['tmdb_id'] as num).toInt(),
  title: json['title'] as String?,
  year: (json['year'] as num?)?.toInt(),
  overview: json['overview'] as String,
  rating: json['rating'] as num?,
  posterUrl: json['poster_url'] as String?,
);

Map<String, dynamic> _$MetadataToJson(Metadata instance) => <String, dynamic>{
  'tmdb_id': instance.tmdbId,
  'title': instance.title,
  'year': instance.year,
  'overview': instance.overview,
  'rating': instance.rating,
  'poster_url': instance.posterUrl,
};
