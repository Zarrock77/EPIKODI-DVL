// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'folder.g.dart';

@JsonSerializable()
class Folder {
  const Folder({required this.name, required this.path});

  factory Folder.fromJson(Map<String, Object?> json) => _$FolderFromJson(json);

  final String name;
  final String path;

  Map<String, Object?> toJson() => _$FolderToJson(this);
}
