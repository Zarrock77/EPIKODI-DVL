// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/pair_request.dart';
import '../models/paired.dart';
import '../models/pairing_code.dart';

part 'pairing_client.g.dart';

@RestApi()
abstract class PairingClient {
  factory PairingClient(Dio dio, {String? baseUrl}) = _PairingClient;

  /// Start Pairing
  @POST('/pairing')
  Future<PairingCode> startPairing();

  /// Pair
  @POST('/pair')
  Future<Paired> pair({@Body() required PairRequest body});
}
