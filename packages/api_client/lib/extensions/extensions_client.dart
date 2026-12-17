// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/extension_list.dart';
import '../models/extension_out.dart';
import '../models/extension_settings.dart';

part 'extensions_client.g.dart';

@RestApi()
abstract class ExtensionsClient {
  factory ExtensionsClient(Dio dio, {String? baseUrl}) = _ExtensionsClient;

  /// List Extensions
  @GET('/extensions')
  Future<ExtensionList> listExtensions();

  /// Install Extension.
  ///
  /// Install a package and start it; 422 lists every problem of an invalid package.
  ///
  /// [package] - the .dvlx package.
  ///
  /// [permissions] - the permissions the user accepted.
  @MultiPart()
  @POST('/extensions')
  Future<ExtensionOut> installExtension({
    @Part(name: 'package') required File package,
    @Part(name: 'permissions') List<String>? permissions = const [],
  });

  /// Start Extension
  @POST('/extensions/{extension_id}/start')
  Future<ExtensionOut> startExtension({
    @Path('extension_id') required String extensionId,
  });

  /// Stop Extension
  @POST('/extensions/{extension_id}/stop')
  Future<ExtensionOut> stopExtension({
    @Path('extension_id') required String extensionId,
  });

  /// Extension Settings
  @GET('/extensions/{extension_id}/settings')
  Future<ExtensionSettings> extensionSettings({
    @Path('extension_id') required String extensionId,
  });

  /// Change Extension Settings.
  ///
  /// Change the settings sent, and no other; a refused value answers 422 and nothing is saved.
  ///
  /// [body] - setting id: its new value, or null for its default.
  @PATCH('/extensions/{extension_id}/settings')
  Future<ExtensionSettings> changeExtensionSettings({
    @Path('extension_id') required String extensionId,
    @Body() required dynamic body,
  });

  /// Remove Extension
  @DELETE('/extensions/{extension_id}')
  Future<void> removeExtension({
    @Path('extension_id') required String extensionId,
  });
}
