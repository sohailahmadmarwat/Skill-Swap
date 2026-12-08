import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/skill_names.dart';

enum SwapRequestStatus { pending, accepted, rejected }

class SwapRequest {
  const SwapRequest({
    required this.id,
    required this.senderUid,
    required this.receiverUid,
    required this.offeredSkill,
    required this.requestedSkill,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.message,
  });

  final String id;
  final String senderUid;
  final String receiverUid;
  final String offeredSkill;
  final String requestedSkill;
  final SwapRequestStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? message;

  factory SwapRequest.fromFirestore(String id, Map<String, dynamic> data) {
    String readString(String key, {int? maxLength}) {
      final value = data[key];
      if (value is! String ||
          value.trim().isEmpty ||
          (maxLength != null && value.length > maxLength)) {
        throw FormatException('Invalid or missing "$key" in swap request.');
      }
      return value;
    }

    DateTime readTimestamp(String key) {
      final value = data[key];
      if (value is Timestamp) return value.toDate().toUtc();
      if (value is DateTime) return value.toUtc();
      throw FormatException('Invalid or missing "$key" in swap request.');
    }

    final senderUid = readString('senderUid', maxLength: 128);
    final receiverUid = readString('receiverUid', maxLength: 128);
    if (senderUid == receiverUid) {
      throw const FormatException('A swap request cannot target its sender.');
    }

    final statusValue = readString('status');
    final status = SwapRequestStatus.values.firstWhere(
      (value) => value.name == statusValue,
      orElse: () =>
          throw FormatException('Invalid status in swap request: $statusValue'),
    );

    String? message;
    if (data.containsKey('message')) {
      final value = data['message'];
      if (value is! String || value.length > 500) {
        throw const FormatException('Invalid "message" in swap request.');
      }
      message = value;
    }

    return SwapRequest(
      id: id,
      senderUid: senderUid,
      receiverUid: receiverUid,
      offeredSkill:
          cleanStoredSkillName(data['offeredSkill']) ?? 'Skill unavailable',
      requestedSkill:
          cleanStoredSkillName(data['requestedSkill']) ?? 'Skill unavailable',
      status: status,
      createdAt: readTimestamp('createdAt'),
      updatedAt: readTimestamp('updatedAt'),
      message: message,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'senderUid': senderUid,
    'receiverUid': receiverUid,
    'offeredSkill': offeredSkill,
    'requestedSkill': requestedSkill,
    'status': status.name,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
    if (message != null) 'message': message,
  };
}
