// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

@JsonEnum()
enum ExtensionFailureReason {
  @JsonValue('cannot_start')
  cannotStart('cannot_start'),
  @JsonValue('crashed')
  crashed('crashed'),
  @JsonValue('no_answer')
  noAnswer('no_answer'),
  @JsonValue('invalid_messages')
  invalidMessages('invalid_messages'),
  @JsonValue('too_much_memory')
  tooMuchMemory('too_much_memory'),
  @JsonValue('too_much_cpu')
  tooMuchCpu('too_much_cpu'),

  /// Default value for all unparsed values, allows backward compatibility when adding new values on the backend.
  $unknown(null);

  const ExtensionFailureReason(this.json);

  factory ExtensionFailureReason.fromJson(String json) =>
      values.firstWhere((e) => e.json == json, orElse: () => $unknown);

  final String? json;

  @override
  String toString() => json?.toString() ?? super.toString();

  /// Returns all defined enum values excluding the $unknown value.
  static List<ExtensionFailureReason> get $valuesDefined =>
      values.where((value) => value != $unknown).toList();
}
