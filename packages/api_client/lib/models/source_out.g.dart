// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'source_out.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SourceOut _$SourceOutFromJson(Map<String, dynamic> json) => SourceOut(
  id: json['id'] as String,
  kind: SourceOutKind.fromJson(json['kind'] as String),
  url: json['url'] as String,
  name: json['name'] as String,
  content: SourceOutContent.fromJson(json['content'] as String),
  lastScanAt: json['last_scan_at'] as String?,
);

Map<String, dynamic> _$SourceOutToJson(SourceOut instance) => <String, dynamic>{
  'id': instance.id,
  'kind': _$SourceOutKindEnumMap[instance.kind]!,
  'url': instance.url,
  'name': instance.name,
  'content': _$SourceOutContentEnumMap[instance.content]!,
  'last_scan_at': instance.lastScanAt,
};

const _$SourceOutKindEnumMap = {
  SourceOutKind.local: 'local',
  SourceOutKind.webdav: 'webdav',
  SourceOutKind.valueExtension: 'extension',
  SourceOutKind.$unknown: r'$unknown',
};

const _$SourceOutContentEnumMap = {
  SourceOutContent.movies: 'movies',
  SourceOutContent.series: 'series',
  SourceOutContent.mixed: 'mixed',
  SourceOutContent.$unknown: r'$unknown',
};
