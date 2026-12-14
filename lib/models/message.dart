import 'package:cloud_firestore/cloud_firestore.dart';

import 'chat_attachment.dart';

class ConversationMessage {
  const ConversationMessage({
    required this.id,
    required this.senderUid,
    required this.text,
    required this.createdAt,
    this.attachment,
  });

  static const maxTextLength = 2000;

  final String id;
  final String senderUid;
  final String text;
  final DateTime createdAt;
  final ChatAttachment? attachment;

  /// One line for the conversation list.
  String get preview => text.isNotEmpty ? text : attachment?.label ?? '';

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
    final attachmentData = data['attachment'];
    final attachment = attachmentData is Map
        ? ChatAttachment.fromMap(Map<String, dynamic>.from(attachmentData))
        : null;
    if (text is! String ||
        (text.isEmpty && attachment == null) ||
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
      attachment: attachment,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'senderUid': senderUid,
    'text': text,
    'createdAt': Timestamp.fromDate(createdAt),
    if (attachment != null) 'attachment': attachment!.toMap(),
  };
}
