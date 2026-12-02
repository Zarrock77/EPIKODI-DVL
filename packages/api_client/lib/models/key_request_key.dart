// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

@JsonEnum()
enum KeyRequestKey {
  @JsonValue('up')
  up('up'),
  @JsonValue('down')
  down('down'),
  @JsonValue('left')
  left('left'),
  @JsonValue('right')
  right('right'),
  @JsonValue('ok')
  ok('ok'),
  @JsonValue('back')
  back('back'),
  @JsonValue('home')
  home('home'),
  @JsonValue('play_pause')
  playPause('play_pause'),

  /// Default value for all unparsed values, allows backward compatibility when adding new values on the backend.
  $unknown(null);

  const KeyRequestKey(this.json);

  factory KeyRequestKey.fromJson(String json) =>
      values.firstWhere((e) => e.json == json, orElse: () => $unknown);

  final String? json;

  @override
  String toString() => json?.toString() ?? super.toString();

  /// Returns all defined enum values excluding the $unknown value.
  static List<KeyRequestKey> get $valuesDefined =>
      values.where((value) => value != $unknown).toList();
}
