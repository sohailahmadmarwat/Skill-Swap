import 'package:cloud_firestore/cloud_firestore.dart';

class ConversationMessage {
  const ConversationMessage({
    required this.id,
    required this.senderUid,
    required this.text,
    required this.createdAt,
  });

  static const maxTextLength = 2000;

  final String id;
  final String senderUid;
  final String text;
  final DateTime createdAt;

  factory ConversationMessage.fromFirestore(
    String id,
    Map<String, dynamic> data,
  ) {
    final senderUid = data['senderUid'];
    final text = data['text'];
    final timestamp = data['createdAt'];
    if (senderUid is! String ||
        senderUid.isEmpty ||
        senderUid.length > 128 ||
        senderUid.trim() != senderUid) {
      throw const FormatException('Invalid sender UID in chat message.');
    }
    if (text is! String ||
        text.isEmpty ||
        text.length > maxTextLength ||
        text.trim() != text) {
      throw const FormatException('Invalid text in chat message.');
    }

    final createdAt = switch (timestamp) {
      Timestamp value => value.toDate().toUtc(),
      DateTime value => value.toUtc(),
      _ => throw const FormatException(
        'Invalid or missing "createdAt" in chat message.',
      ),
    };

    return ConversationMessage(
      id: id,
      senderUid: senderUid,
      text: text,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'senderUid': senderUid,
    'text': text,
    'createdAt': Timestamp.fromDate(createdAt),
  };
}
