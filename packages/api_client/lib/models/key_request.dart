// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'key_request_key.dart';

part 'key_request.g.dart';

/// A key of the remote on the phone (ADR 0003, section 8).
@JsonSerializable()
class KeyRequest {
  const KeyRequest({required this.key});

  factory KeyRequest.fromJson(Map<String, Object?> json) =>
      _$KeyRequestFromJson(json);

  final KeyRequestKey key;

  Map<String, Object?> toJson() => _$KeyRequestToJson(this);
}
