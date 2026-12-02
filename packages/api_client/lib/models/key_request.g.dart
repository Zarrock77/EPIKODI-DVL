// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'key_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

KeyRequest _$KeyRequestFromJson(Map<String, dynamic> json) =>
    KeyRequest(key: KeyRequestKey.fromJson(json['key'] as String));

Map<String, dynamic> _$KeyRequestToJson(KeyRequest instance) =>
    <String, dynamic>{'key': _$KeyRequestKeyEnumMap[instance.key]!};

const _$KeyRequestKeyEnumMap = {
  KeyRequestKey.up: 'up',
  KeyRequestKey.down: 'down',
  KeyRequestKey.left: 'left',
  KeyRequestKey.right: 'right',
  KeyRequestKey.ok: 'ok',
  KeyRequestKey.back: 'back',
  KeyRequestKey.home: 'home',
  KeyRequestKey.playPause: 'play_pause',
  KeyRequestKey.$unknown: r'$unknown',
};
