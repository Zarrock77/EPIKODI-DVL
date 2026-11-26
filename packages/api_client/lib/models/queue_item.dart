// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'queue_item.g.dart';

@JsonSerializable()
class QueueItem {
  const QueueItem({required this.mediaId, required this.title});

  factory QueueItem.fromJson(Map<String, Object?> json) =>
      _$QueueItemFromJson(json);

  @JsonKey(name: 'media_id')
  final String? mediaId;
  final String? title;

  Map<String, Object?> toJson() => _$QueueItemToJson(this);
}
