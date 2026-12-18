import 'package:cloud_firestore/cloud_firestore.dart';

/// Shown in the conversation list, so it does not have to open every chat.
typedef LastMessage = ({String id, String senderUid, String text});

class Conversation {
  const Conversation({
    required this.id,
    required this.requestId,
    required this.participantUids,
    required this.createdAt,
    required this.updatedAt,
    this.lastMessage,
    this.unread = const {},
    this.readAt = const {},
  });

  final String id;
  final String requestId;
  final List<String> participantUids;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Null for a new chat, and for one last used with an older app version.
  final LastMessage? lastMessage;

  /// Unread messages and the last time the chat was read, by student.
  final Map<String, int> unread;
  final Map<String, DateTime> readAt;

  int unreadFor(String? uid) => unread[uid] ?? 0;

  String? otherUid(String? uid) => participantUids.contains(uid)
      ? participantUids.firstWhere((item) => item != uid)
      : null;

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

    final last = data['lastMessage'];
    final unread = data['unread'];
    final readAt = data['readAt'];
    return Conversation(
      id: id,
      requestId: requestId,
      participantUids: List<String>.unmodifiable(participants.cast<String>()),
      createdAt: readTimestamp('createdAt'),
      updatedAt: readTimestamp('updatedAt'),
      lastMessage: last is Map
          ? (
              id: '${last['id']}',
              senderUid: '${last['senderUid']}',
              text: '${last['text']}',
            )
          : null,
      unread: {
        if (unread is Map)
          for (final MapEntry(:key, :value) in unread.entries)
            if (value is int) '$key': value,
      },
      readAt: {
        if (readAt is Map)
          for (final MapEntry(:key, :value) in readAt.entries)
            if (value is Timestamp) '$key': value.toDate().toUtc(),
      },
    );
  }

  Map<String, dynamic> toFirestore() => {
    'requestId': requestId,
    'participantUids': participantUids,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
  };
}
