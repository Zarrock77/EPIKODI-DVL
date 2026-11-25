// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'folder_list.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

FolderList _$FolderListFromJson(Map<String, dynamic> json) => FolderList(
  path: json['path'] as String?,
  parent: json['parent'] as String?,
  folders: (json['folders'] as List<dynamic>)
      .map((e) => Folder.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$FolderListToJson(FolderList instance) =>
    <String, dynamic>{
      'path': instance.path,
      'parent': instance.parent,
      'folders': instance.folders,
    };
