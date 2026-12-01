// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'pairing_code.g.dart';

@JsonSerializable()
class PairingCode {
  const PairingCode({
    required this.code,
    required this.expiresIn,
    required this.pairingUri,
  });

  factory PairingCode.fromJson(Map<String, Object?> json) =>
      _$PairingCodeFromJson(json);

  final String code;
  @JsonKey(name: 'expires_in')
  final int expiresIn;
  @JsonKey(name: 'pairing_uri')
  final String? pairingUri;

  Map<String, Object?> toJson() => _$PairingCodeToJson(this);
}
