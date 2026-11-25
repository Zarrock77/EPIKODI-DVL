// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'folder.dart';

part 'folder_list.g.dart';

@JsonSerializable()
class FolderList {
  const FolderList({
    required this.path,
    required this.parent,
    required this.folders,
  });

  factory FolderList.fromJson(Map<String, Object?> json) =>
      _$FolderListFromJson(json);

  final String? path;
  final String? parent;
  final List<Folder> folders;

  Map<String, Object?> toJson() => _$FolderListToJson(this);
}
