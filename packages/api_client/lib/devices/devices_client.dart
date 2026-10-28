// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/device_out.dart';

part 'devices_client.g.dart';

@RestApi()
abstract class DevicesClient {
  factory DevicesClient(Dio dio, {String? baseUrl}) = _DevicesClient;

  /// List Devices
  @GET('/devices')
  Future<List<DeviceOut>> listDevices();

  /// Revoke Device
  @DELETE('/devices/{device_id}')
  Future<void> revokeDevice({@Path('device_id') required String deviceId});
}
