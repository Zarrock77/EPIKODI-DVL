// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'media_file.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

MediaFile _$MediaFileFromJson(Map<String, dynamic> json) => MediaFile(
  mediaId: (json['media_id'] as num).toInt(),
  path: json['path'] as String,
  streamUrl: json['stream_url'] as String,
  toReview: json['to_review'] as bool,
);

Map<String, dynamic> _$MediaFileToJson(MediaFile instance) => <String, dynamic>{
  'media_id': instance.mediaId,
  'path': instance.path,
  'stream_url': instance.streamUrl,
  'to_review': instance.toReview,
};
