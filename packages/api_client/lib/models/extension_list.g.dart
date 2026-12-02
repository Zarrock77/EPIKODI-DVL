// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'extension_list.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ExtensionList _$ExtensionListFromJson(Map<String, dynamic> json) =>
    ExtensionList(
      items: (json['items'] as List<dynamic>)
          .map((e) => ExtensionOut.fromJson(e as Map<String, dynamic>))
          .toList(),
    );

Map<String, dynamic> _$ExtensionListToJson(ExtensionList instance) =>
    <String, dynamic>{'items': instance.items};
