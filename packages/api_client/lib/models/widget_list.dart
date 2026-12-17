// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'widget_out.dart';

part 'widget_list.g.dart';

@JsonSerializable()
class WidgetList {
  const WidgetList({required this.items});

  factory WidgetList.fromJson(Map<String, Object?> json) =>
      _$WidgetListFromJson(json);

  final List<WidgetOut> items;

  Map<String, Object?> toJson() => _$WidgetListToJson(this);
}
