// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'queue_item.dart';

part 'queue.g.dart';

@JsonSerializable()
class Queue {
  const Queue({this.index, this.items = const []});

  factory Queue.fromJson(Map<String, Object?> json) => _$QueueFromJson(json);

  final List<QueueItem> items;
  final int? index;

  Map<String, Object?> toJson() => _$QueueToJson(this);
}
