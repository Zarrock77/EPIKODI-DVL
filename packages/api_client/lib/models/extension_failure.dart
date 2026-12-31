// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'extension_failure_reason.dart';

part 'extension_failure.g.dart';

/// Why the extension last failed (docs/daemon/extension-runtime.md, « Failures »).
@JsonSerializable()
class ExtensionFailure {
  const ExtensionFailure({
    required this.reason,
    required this.detail,
    required this.at,
  });

  factory ExtensionFailure.fromJson(Map<String, Object?> json) =>
      _$ExtensionFailureFromJson(json);

  final ExtensionFailureReason reason;
  final String detail;
  final DateTime at;

  Map<String, Object?> toJson() => _$ExtensionFailureToJson(this);
}
