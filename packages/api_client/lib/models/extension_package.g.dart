// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'extension_package.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ExtensionPackage _$ExtensionPackageFromJson(Map<String, dynamic> json) =>
    ExtensionPackage(
      id: json['id'] as String,
      name: json['name'] as String,
      version: json['version'] as String,
      author: json['author'] as String,
      description: json['description'] as String,
      type: json['type'] as String,
      permissions: (json['permissions'] as List<dynamic>)
          .map((e) => e as String)
          .toList(),
      installedVersion: json['installed_version'] as String?,
      sha256: json['sha256'] as String,
    );

Map<String, dynamic> _$ExtensionPackageToJson(ExtensionPackage instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'version': instance.version,
      'author': instance.author,
      'description': instance.description,
      'type': instance.type,
      'permissions': instance.permissions,
      'installed_version': instance.installedVersion,
      'sha256': instance.sha256,
    };
