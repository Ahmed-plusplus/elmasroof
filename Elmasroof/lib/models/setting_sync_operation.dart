import 'dart:convert';

class SettingSyncOperation {
  final String operationId;
  final String sourceUid;
  final String linkedUid;
  final String childName;
  final String settingType;
  final int? currencyId;
  final double? incrementValue;
  final String? punishmentUntilIso;
  final DateTime createdAt;

  SettingSyncOperation({
    required this.operationId,
    required this.sourceUid,
    required this.linkedUid,
    required this.childName,
    required this.settingType,
    this.currencyId,
    this.incrementValue,
    this.punishmentUntilIso,
    required this.createdAt,
  });

  factory SettingSyncOperation.fromJson(Map<String, dynamic> json) {
    return SettingSyncOperation(
      operationId: json['operationId'] as String,
      sourceUid: json['sourceUid'] as String,
      linkedUid: json['linkedUid'] as String,
      childName: json['childName'] as String,
      settingType: json['settingType'] as String,
      currencyId: json['currencyId'] as int?,
      incrementValue: (json['incrementValue'] as num?)?.toDouble(),
      punishmentUntilIso: json['punishmentUntil'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }

  Map<String, dynamic> toMap() => {
        'operationId': operationId,
        'sourceUid': sourceUid,
        'linkedUid': linkedUid,
        'childName': childName,
        'settingType': settingType,
        'currencyId': currencyId,
        'incrementValue': incrementValue,
        'punishmentUntil': punishmentUntilIso,
        'createdAt': createdAt.toIso8601String(),
      };

  String toQrPayload() => jsonEncode({
        'type': 'child_setting_sync',
        'app': 'Elmasroof',
        'data': toMap(),
      });
}
