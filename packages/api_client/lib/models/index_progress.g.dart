// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'index_progress.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

IndexProgress _$IndexProgressFromJson(Map<String, dynamic> json) =>
    IndexProgress(
      error: json['error'] as String?,
      enrichment: json['enrichment'] == null
          ? null
          : EnrichmentProgress.fromJson(
              json['enrichment'] as Map<String, dynamic>,
            ),
      state: json['state'] == null
          ? IndexProgressState.idle
          : IndexProgressState.fromJson(json['state'] as String),
      found: (json['found'] as num?)?.toInt() ?? 0,
      added: (json['added'] as num?)?.toInt() ?? 0,
      modified: (json['modified'] as num?)?.toInt() ?? 0,
      deleted: (json['deleted'] as num?)?.toInt() ?? 0,
      renamed: (json['renamed'] as num?)?.toInt() ?? 0,
      toReview: (json['to_review'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$IndexProgressToJson(IndexProgress instance) =>
    <String, dynamic>{
      'state': _$IndexProgressStateEnumMap[instance.state]!,
      'found': instance.found,
      'added': instance.added,
      'modified': instance.modified,
      'deleted': instance.deleted,
      'renamed': instance.renamed,
      'to_review': instance.toReview,
      'error': instance.error,
      'enrichment': instance.enrichment,
    };

const _$IndexProgressStateEnumMap = {
  IndexProgressState.idle: 'idle',
  IndexProgressState.running: 'running',
  IndexProgressState.done: 'done',
  IndexProgressState.failed: 'failed',
  IndexProgressState.$unknown: r'$unknown',
};
