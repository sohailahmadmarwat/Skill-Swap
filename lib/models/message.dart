import 'package:cloud_firestore/cloud_firestore.dart';

import 'chat_attachment.dart';

/// The message being answered, copied so it shows without loading it.
typedef MessageReply = ({String id, String senderUid, String text});

/// The entry a finished call leaves in the chat.
class CallEntry {
  const CallEntry({
    required this.video,
    required this.status,
    required this.length,
  });

  final bool video;

  /// 'ended', 'declined' or 'missed'.
  final String status;
  final Duration length;

  bool get missed => status == 'missed';

  static String labelFor({required bool video, required String status}) {
    final kind = video ? 'video call' : 'voice call';
    return switch (status) {
      'missed' => 'Missed $kind',
      'declined' => 'Declined $kind',
      _ => '${kind[0].toUpperCase()}${kind.substring(1)}',
    };
  }

  String get label => labelFor(video: video, status: status);
}

class ConversationMessage {
  const ConversationMessage({
    required this.id,
    required this.senderUid,
    required this.text,
    required this.createdAt,
    this.attachment,
    this.replyTo,
    this.call,
  });

  static const maxTextLength = 2000;

  final String id;
  final String senderUid;
  final String text;
  final DateTime createdAt;
  final ChatAttachment? attachment;
  final MessageReply? replyTo;
  final CallEntry? call;

  /// One line for the conversation list.
  String get preview =>
      text.isNotEmpty ? text : attachment?.label ?? call?.label ?? '';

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
    final callData = data['call'];
    final call = callData is Map
        ? CallEntry(
            video: callData['video'] == true,
            status: '${callData['status']}',
            length: Duration(seconds: callData['seconds'] as int? ?? 0),
          )
        : null;
    final replyData = data['replyTo'];
    if (text is! String ||
        (text.isEmpty && attachment == null && call == null) ||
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
      call: call,
      replyTo: replyData is Map
          ? (
              id: '${replyData['id']}',
              senderUid: '${replyData['senderUid']}',
              text: '${replyData['text']}',
            )
          : null,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'senderUid': senderUid,
    'text': text,
    'createdAt': Timestamp.fromDate(createdAt),
    if (attachment != null) 'attachment': attachment!.toMap(),
  };
}
