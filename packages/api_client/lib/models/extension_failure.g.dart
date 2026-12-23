// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'extension_failure.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ExtensionFailure _$ExtensionFailureFromJson(Map<String, dynamic> json) =>
    ExtensionFailure(
      reason: ExtensionFailureReason.fromJson(json['reason'] as String),
      detail: json['detail'] as String,
      at: DateTime.parse(json['at'] as String),
    );

Map<String, dynamic> _$ExtensionFailureToJson(ExtensionFailure instance) =>
    <String, dynamic>{
      'reason': _$ExtensionFailureReasonEnumMap[instance.reason]!,
      'detail': instance.detail,
      'at': instance.at.toIso8601String(),
    };

const _$ExtensionFailureReasonEnumMap = {
  ExtensionFailureReason.cannotStart: 'cannot_start',
  ExtensionFailureReason.crashed: 'crashed',
  ExtensionFailureReason.noAnswer: 'no_answer',
  ExtensionFailureReason.invalidMessages: 'invalid_messages',
  ExtensionFailureReason.tooMuchMemory: 'too_much_memory',
  ExtensionFailureReason.tooMuchCpu: 'too_much_cpu',
  ExtensionFailureReason.$unknown: r'$unknown',
};
