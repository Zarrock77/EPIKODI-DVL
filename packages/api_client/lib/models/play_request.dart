// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'play_request.g.dart';

@JsonSerializable()
class PlayRequest {
  const PlayRequest({required this.url, required this.title});

  factory PlayRequest.fromJson(Map<String, Object?> json) =>
      _$PlayRequestFromJson(json);

  final String url;
  final String title;

  Map<String, Object?> toJson() => _$PlayRequestToJson(this);
}
