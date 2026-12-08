import 'package:cloud_firestore/cloud_firestore.dart';

class Conversation {
  const Conversation({
    required this.id,
    required this.requestId,
    required this.participantUids,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String requestId;
  final List<String> participantUids;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory Conversation.fromFirestore(String id, Map<String, dynamic> data) {
    final requestId = data['requestId'];
    final participants = data['participantUids'];
    if (requestId is! String ||
        requestId.isEmpty ||
        requestId != id ||
        participants is! List ||
        participants.length != 2 ||
        participants.any(
          (uid) =>
              uid is! String ||
              uid.isEmpty ||
              uid.length > 128 ||
              uid.trim() != uid,
        ) ||
        participants[0] == participants[1]) {
      throw const FormatException('Invalid conversation identity fields.');
    }

    DateTime readTimestamp(String key) {
      final value = data[key];
      if (value is Timestamp) return value.toDate().toUtc();
      if (value is DateTime) return value.toUtc();
      throw FormatException('Invalid or missing "$key" in conversation.');
    }

    return Conversation(
      id: id,
      requestId: requestId,
      participantUids: List<String>.unmodifiable(participants.cast<String>()),
      createdAt: readTimestamp('createdAt'),
      updatedAt: readTimestamp('updatedAt'),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'requestId': requestId,
    'participantUids': participantUids,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
  };
}
