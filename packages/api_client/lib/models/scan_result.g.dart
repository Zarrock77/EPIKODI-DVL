// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'scan_result.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ScanResult _$ScanResultFromJson(Map<String, dynamic> json) => ScanResult(
  source: json['source'] as String,
  items: (json['items'] as List<dynamic>)
      .map((e) => MediaItem.fromJson(e as Map<String, dynamic>))
      .toList(),
  errors: (json['errors'] as List<dynamic>).map((e) => e as String).toList(),
  tmdb: ScanResultTmdb.fromJson(json['tmdb'] as String),
  attribution: json['attribution'] as String,
);

Map<String, dynamic> _$ScanResultToJson(ScanResult instance) =>
    <String, dynamic>{
      'source': instance.source,
      'items': instance.items,
      'errors': instance.errors,
      'tmdb': _$ScanResultTmdbEnumMap[instance.tmdb]!,
      'attribution': instance.attribution,
    };

const _$ScanResultTmdbEnumMap = {
  ScanResultTmdb.ok: 'ok',
  ScanResultTmdb.noToken: 'no_token',
  ScanResultTmdb.unavailable: 'unavailable',
  ScanResultTmdb.$unknown: r'$unknown',
};
