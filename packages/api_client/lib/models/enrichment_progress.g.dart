// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'enrichment_progress.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

EnrichmentProgress _$EnrichmentProgressFromJson(Map<String, dynamic> json) =>
    EnrichmentProgress(
      state: json['state'] == null
          ? EnrichmentProgressState.idle
          : EnrichmentProgressState.fromJson(json['state'] as String),
      matched: (json['matched'] as num?)?.toInt() ?? 0,
      notFound: (json['not_found'] as num?)?.toInt() ?? 0,
      left: (json['left'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$EnrichmentProgressToJson(EnrichmentProgress instance) =>
    <String, dynamic>{
      'state': _$EnrichmentProgressStateEnumMap[instance.state]!,
      'matched': instance.matched,
      'not_found': instance.notFound,
      'left': instance.left,
    };

const _$EnrichmentProgressStateEnumMap = {
  EnrichmentProgressState.idle: 'idle',
  EnrichmentProgressState.running: 'running',
  EnrichmentProgressState.done: 'done',
  EnrichmentProgressState.noToken: 'no_token',
  EnrichmentProgressState.tokenRefused: 'token_refused',
  EnrichmentProgressState.unavailable: 'unavailable',
  EnrichmentProgressState.failed: 'failed',
  EnrichmentProgressState.$unknown: r'$unknown',
};
