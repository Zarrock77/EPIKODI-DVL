// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'external_subtitle.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ExternalSubtitle _$ExternalSubtitleFromJson(Map<String, dynamic> json) =>
    ExternalSubtitle(
      id: (json['id'] as num).toInt(),
      language: json['language'] as String?,
      forced: json['forced'] as bool,
      hearingImpaired: json['hearing_impaired'] as bool,
      format: ExternalSubtitleFormat.fromJson(json['format'] as String),
      fileName: json['file_name'] as String,
      url: json['url'] as String,
    );

Map<String, dynamic> _$ExternalSubtitleToJson(ExternalSubtitle instance) =>
    <String, dynamic>{
      'id': instance.id,
      'language': instance.language,
      'forced': instance.forced,
      'hearing_impaired': instance.hearingImpaired,
      'format': _$ExternalSubtitleFormatEnumMap[instance.format]!,
      'file_name': instance.fileName,
      'url': instance.url,
    };

const _$ExternalSubtitleFormatEnumMap = {
  ExternalSubtitleFormat.srt: 'srt',
  ExternalSubtitleFormat.vtt: 'vtt',
  ExternalSubtitleFormat.ass: 'ass',
  ExternalSubtitleFormat.$unknown: r'$unknown',
};
