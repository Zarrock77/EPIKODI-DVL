// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

@JsonEnum()
enum EnrichmentProgressState {
  @JsonValue('idle')
  idle('idle'),
  @JsonValue('running')
  running('running'),
  @JsonValue('done')
  done('done'),
  @JsonValue('no_token')
  noToken('no_token'),
  @JsonValue('token_refused')
  tokenRefused('token_refused'),
  @JsonValue('unavailable')
  unavailable('unavailable'),
  @JsonValue('failed')
  failed('failed'),

  /// Default value for all unparsed values, allows backward compatibility when adding new values on the backend.
  $unknown(null);

  const EnrichmentProgressState(this.json);

  factory EnrichmentProgressState.fromJson(String json) =>
      values.firstWhere((e) => e.json == json, orElse: () => $unknown);

  final String? json;

  @override
  String toString() => json?.toString() ?? super.toString();

  /// Returns all defined enum values excluding the $unknown value.
  static List<EnrichmentProgressState> get $valuesDefined =>
      values.where((value) => value != $unknown).toList();
}
