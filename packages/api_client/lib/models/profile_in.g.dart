// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'profile_in.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ProfileIn _$ProfileInFromJson(Map<String, dynamic> json) => ProfileIn(
  name: json['name'] as String,
  isChild: json['is_child'] as bool? ?? false,
  avatar: json['avatar'] as String?,
  maxAgeRating: (json['max_age_rating'] as num?)?.toInt(),
  pin: json['pin'] as String?,
);

Map<String, dynamic> _$ProfileInToJson(ProfileIn instance) => <String, dynamic>{
  'name': instance.name,
  'avatar': instance.avatar,
  'is_child': instance.isChild,
  'max_age_rating': instance.maxAgeRating,
  'pin': instance.pin,
};
