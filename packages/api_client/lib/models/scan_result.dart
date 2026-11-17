// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'media_item.dart';
import 'scan_result_tmdb.dart';

part 'scan_result.g.dart';

@JsonSerializable()
class ScanResult {
  const ScanResult({
    required this.source,
    required this.items,
    required this.errors,
    required this.tmdb,
    required this.attribution,
  });

  factory ScanResult.fromJson(Map<String, Object?> json) =>
      _$ScanResultFromJson(json);

  final String source;
  final List<MediaItem> items;
  final List<String> errors;
  final ScanResultTmdb tmdb;
  final String attribution;

  Map<String, Object?> toJson() => _$ScanResultToJson(this);
}
