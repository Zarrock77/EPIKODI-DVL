// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'enrichment_progress.dart';
import 'index_progress_state.dart';

part 'index_progress.g.dart';

@JsonSerializable()
class IndexProgress {
  const IndexProgress({
    this.error,
    this.enrichment,
    this.state = IndexProgressState.idle,
    this.found = 0,
    this.added = 0,
    this.modified = 0,
    this.deleted = 0,
    this.renamed = 0,
    this.toReview = 0,
  });

  factory IndexProgress.fromJson(Map<String, Object?> json) =>
      _$IndexProgressFromJson(json);

  final IndexProgressState state;
  final int found;
  final int added;
  final int modified;
  final int deleted;
  final int renamed;
  @JsonKey(name: 'to_review')
  final int toReview;
  final String? error;
  final EnrichmentProgress? enrichment;

  Map<String, Object?> toJson() => _$IndexProgressToJson(this);
}
