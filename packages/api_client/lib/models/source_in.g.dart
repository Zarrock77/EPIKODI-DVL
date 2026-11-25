// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'source_in.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SourceIn _$SourceInFromJson(Map<String, dynamic> json) => SourceIn(
  kind: SourceInKind.fromJson(json['kind'] as String),
  url: json['url'] as String,
  name: json['name'] as String,
  content: SourceInContent.fromJson(json['content'] as String),
  username: json['username'] as String?,
  password: json['password'] as String?,
);

Map<String, dynamic> _$SourceInToJson(SourceIn instance) => <String, dynamic>{
  'kind': _$SourceInKindEnumMap[instance.kind]!,
  'url': instance.url,
  'name': instance.name,
  'content': _$SourceInContentEnumMap[instance.content]!,
  'username': instance.username,
  'password': instance.password,
};

const _$SourceInKindEnumMap = {
  SourceInKind.local: 'local',
  SourceInKind.webdav: 'webdav',
  SourceInKind.$unknown: r'$unknown',
};

const _$SourceInContentEnumMap = {
  SourceInContent.movies: 'movies',
  SourceInContent.series: 'series',
  SourceInContent.mixed: 'mixed',
  SourceInContent.$unknown: r'$unknown',
};
