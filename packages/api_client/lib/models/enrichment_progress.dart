// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'enrichment_progress_state.dart';

part 'enrichment_progress.g.dart';

/// The TMDB enrichment that follows each index run (docs/daemon/enrichment.md).
@JsonSerializable()
class EnrichmentProgress {
  const EnrichmentProgress({
    this.state = EnrichmentProgressState.idle,
    this.matched = 0,
    this.notFound = 0,
    this.left = 0,
  });

  factory EnrichmentProgress.fromJson(Map<String, Object?> json) =>
      _$EnrichmentProgressFromJson(json);

  final EnrichmentProgressState state;
  final int matched;
  @JsonKey(name: 'not_found')
  final int notFound;
  final int left;

  Map<String, Object?> toJson() => _$EnrichmentProgressToJson(this);
}
