// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/extension_list.dart';
import '../models/extension_out.dart';
import '../models/extension_package.dart';
import '../models/extension_settings.dart';
import '../models/widget_list.dart';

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
  ///
  /// [sha256] - the digest POST /extensions/inspect gave: another package is refused.
  @MultiPart()
  @POST('/extensions')
  Future<ExtensionOut> installExtension({
    @Part(name: 'package') required File package,
    @Part(name: 'sha256') String? sha256,
    @Part(name: 'permissions') List<String>? permissions = const [],
  });

  /// Inspect Extension.
  ///
  /// What the package asks for, checked as an installation does; nothing is installed, run nor kept.
  ///
  /// [package] - the .dvlx package.
  @MultiPart()
  @POST('/extensions/inspect')
  Future<ExtensionPackage> inspectExtension({
    @Part(name: 'package') required File package,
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

  /// List Widgets.
  ///
  /// The cards of the running extensions that hold `widget`; one that never gave a valid card is not.
  /// listed. `widget.changed` on /ws/events says when to read them again.
  @GET('/widgets')
  Future<WidgetList> listWidgets();

  /// Run Widget Action.
  ///
  /// Run an action of the card (`widget.action`); answers once the card was asked again after it.
  @POST('/widgets/{extension_id}/actions/{action_id}')
  Future<void> runWidgetAction({
    @Path('extension_id') required String extensionId,
    @Path('action_id') required String actionId,
  });

  /// Extension Asset.
  ///
  /// An image of the assets/ folder of the package, and no other file of it.
  @GET('/extensions/{extension_id}/assets/{name}')
  Future<void> extensionAsset({
    @Path('extension_id') required String extensionId,
    @Path('name') required String name,
  });

  /// Remove Extension
  @DELETE('/extensions/{extension_id}')
  Future<void> removeExtension({
    @Path('extension_id') required String extensionId,
  });
}
