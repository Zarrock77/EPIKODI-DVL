// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'avatar_list.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AvatarList _$AvatarListFromJson(Map<String, dynamic> json) => AvatarList(
  items: (json['items'] as List<dynamic>)
      .map((e) => Avatar.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$AvatarListToJson(AvatarList instance) =>
    <String, dynamic>{'items': instance.items};
