// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:dio/dio.dart';

import 'catalogue/catalogue_client.dart';
import 'profiles/profiles_client.dart';
import 'extensions/extensions_client.dart';
import 'health/health_client.dart';
import 'pairing/pairing_client.dart';
import 'devices/devices_client.dart';
import 'sources/sources_client.dart';
import 'player/player_client.dart';
import 'remote/remote_client.dart';

/// mediad (POC) `v1`
class RestClient {
  RestClient(Dio dio, {String? baseUrl}) : _dio = dio, _baseUrl = baseUrl;

  final Dio _dio;
  final String? _baseUrl;

  static String get version => '1';

  CatalogueClient? _catalogue;
  ProfilesClient? _profiles;
  ExtensionsClient? _extensions;
  HealthClient? _health;
  PairingClient? _pairing;
  DevicesClient? _devices;
  SourcesClient? _sources;
  PlayerClient? _player;
  RemoteClient? _remote;

  CatalogueClient get catalogue =>
      _catalogue ??= CatalogueClient(_dio, baseUrl: _baseUrl);

  ProfilesClient get profiles =>
      _profiles ??= ProfilesClient(_dio, baseUrl: _baseUrl);

  ExtensionsClient get extensions =>
      _extensions ??= ExtensionsClient(_dio, baseUrl: _baseUrl);

  HealthClient get health => _health ??= HealthClient(_dio, baseUrl: _baseUrl);

  PairingClient get pairing =>
      _pairing ??= PairingClient(_dio, baseUrl: _baseUrl);

  DevicesClient get devices =>
      _devices ??= DevicesClient(_dio, baseUrl: _baseUrl);

  SourcesClient get sources =>
      _sources ??= SourcesClient(_dio, baseUrl: _baseUrl);

  PlayerClient get player => _player ??= PlayerClient(_dio, baseUrl: _baseUrl);

  RemoteClient get remote => _remote ??= RemoteClient(_dio, baseUrl: _baseUrl);
}
