// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:json_annotation/json_annotation.dart';

import 'resume_item.dart';

part 'resume_page.g.dart';

@JsonSerializable()
class ResumePage {
  const ResumePage({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
    required this.attribution,
  });

  factory ResumePage.fromJson(Map<String, Object?> json) =>
      _$ResumePageFromJson(json);

  final List<ResumeItem> items;
  final int total;
  final int limit;
  final int offset;
  final String? attribution;

  Map<String, Object?> toJson() => _$ResumePageToJson(this);
}
