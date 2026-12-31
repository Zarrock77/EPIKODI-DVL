// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'widget_list.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

WidgetList _$WidgetListFromJson(Map<String, dynamic> json) => WidgetList(
  items: (json['items'] as List<dynamic>)
      .map((e) => WidgetOut.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$WidgetListToJson(WidgetList instance) =>
    <String, dynamic>{'items': instance.items};
