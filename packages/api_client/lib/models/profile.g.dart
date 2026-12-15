// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'profile.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Profile _$ProfileFromJson(Map<String, dynamic> json) => Profile(
  id: (json['id'] as num).toInt(),
  name: json['name'] as String,
  avatar: json['avatar'] as String?,
  avatarUrl: json['avatar_url'] as String?,
  createdAt: json['created_at'] as String,
  maxAgeRating: (json['max_age_rating'] as num?)?.toInt(),
  isChild: json['is_child'] as bool? ?? false,
);

Map<String, dynamic> _$ProfileToJson(Profile instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'avatar': instance.avatar,
  'avatar_url': instance.avatarUrl,
  'created_at': instance.createdAt,
  'is_child': instance.isChild,
  'max_age_rating': instance.maxAgeRating,
};
