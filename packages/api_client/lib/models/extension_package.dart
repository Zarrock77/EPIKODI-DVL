// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

part 'extension_package.g.dart';

/// What a package says of itself, for the user to accept its permissions before it is installed.
@JsonSerializable()
class ExtensionPackage {
  const ExtensionPackage({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    required this.description,
    required this.type,
    required this.permissions,
    required this.installedVersion,
    required this.sha256,
  });

  factory ExtensionPackage.fromJson(Map<String, Object?> json) =>
      _$ExtensionPackageFromJson(json);

  final String id;
  final String name;
  final String version;
  final String author;
  final String description;
  final String type;
  final List<String> permissions;
  @JsonKey(name: 'installed_version')
  final String? installedVersion;
  final String sha256;

  Map<String, Object?> toJson() => _$ExtensionPackageToJson(this);
}
