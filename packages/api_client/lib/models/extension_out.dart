// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'extension_failure.dart';
import 'extension_out_state.dart';

part 'extension_out.g.dart';

@JsonSerializable()
class ExtensionOut {
  const ExtensionOut({
    required this.id,
    required this.name,
    required this.version,
    required this.type,
    required this.state,
    required this.permissions,
    required this.failure,
  });

  factory ExtensionOut.fromJson(Map<String, Object?> json) =>
      _$ExtensionOutFromJson(json);

  final String id;
  final String name;
  final String version;
  final String type;
  final ExtensionOutState state;
  final List<String> permissions;
  final ExtensionFailure? failure;

  Map<String, Object?> toJson() => _$ExtensionOutToJson(this);
}
