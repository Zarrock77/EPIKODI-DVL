// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'extension_out.dart';

part 'extension_list.g.dart';

@JsonSerializable()
class ExtensionList {
  const ExtensionList({required this.items});

  factory ExtensionList.fromJson(Map<String, Object?> json) =>
      _$ExtensionListFromJson(json);

  final List<ExtensionOut> items;

  Map<String, Object?> toJson() => _$ExtensionListToJson(this);
}
