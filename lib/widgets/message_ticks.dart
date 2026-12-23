import 'dart:async';

import 'package:flutter/material.dart';

import '../models/conversation.dart';
import '../services/cloud_firestore_services.dart';
import '../services/presence.dart';
import '../theme/colors.dart';

/// How far a sent message has come.
enum MessageStatus {
  sending('Sending', Icons.schedule_rounded),
  sent('Sent', Icons.done_rounded),
  delivered('Delivered', Icons.done_all_rounded),
  read('Read', Icons.done_all_rounded);

  const MessageStatus(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The ticks of a sent message: a clock while sending, one tick when sent, two
/// when the other student is online or has been since, two coloured ones when
/// read.
class MessageTicks extends StatelessWidget {
  const MessageTicks(this.status, {super.key, this.color, this.size = 15});

  final MessageStatus status;

  /// The colour of every state except read.
  final Color? color;
  final double size;

  /// Draws the icon that belongs to the status.
  @override
  Widget build(BuildContext context) => Icon(
    status.icon,
    size: size,
    color: status == MessageStatus.read
        ? AppColors.accent
        : color ?? AppColors.textSecondary,
    semanticLabel: status.label,
  );
}

/// The same ticks in the chat list, for a last message sent by this student.
/// It listens to the other student only while it is on the screen.
class LastMessageTicks extends StatefulWidget {
  const LastMessageTicks({
    super.key,
    required this.conversation,
    required this.otherUid,
    required this.service,
  });

  final Conversation conversation;
  final String otherUid;
  final CloudFirestoreService service;

  @override
  State<LastMessageTicks> createState() => _LastMessageTicksState();
}

class _LastMessageTicksState extends State<LastMessageTicks> {
  StreamSubscription<PresenceValue?>? _subscription;
  final DeliveryTracker _delivery = DeliveryTracker();

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(LastMessageTicks old) {
    super.didUpdateWidget(old);
    if (old.otherUid != widget.otherUid) _listen();
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  void _listen() {
    unawaited(_subscription?.cancel());
    try {
      _subscription = widget.service.watchPresence(widget.otherUid).listen(
        (value) {
          if (mounted) setState(() => _delivery.update(value));
        },
        // Without it the message simply keeps one tick.
        onError: (Object error) => debugPrint('Delivery ticks: $error'),
      );
    } catch (error) {
      debugPrint('Delivery ticks: $error');
    }
  }

  /// Draws the ticks with the newest status.
  @override
  Widget build(BuildContext context) => MessageTicks(
    _delivery.statusOf(
      sentAt: widget.conversation.updatedAt,
      readAt: widget.conversation.readAt[widget.otherUid],
    ),
  );
}

/// Works out the ticks from what is known about the other student.
class DeliveryTracker {
  PresenceValue? _presence;
  DateTime? _onlineUntil;

  void update(PresenceValue? value) {
    _presence = value;
    if (value == null) return;
    final until = Presence.isOnline(value) ? DateTime.now() : value.lastSeen;
    // Never goes back, so two ticks do not turn into one again.
    if (_onlineUntil == null || until.isAfter(_onlineUntil!)) {
      _onlineUntil = until;
    }
  }

  MessageStatus statusOf({required DateTime sentAt, DateTime? readAt}) {
    if (readAt != null && !sentAt.isAfter(readAt)) return MessageStatus.read;
    final until = _onlineUntil;
    final reached =
        Presence.isOnline(_presence) ||
        (until != null && !sentAt.isAfter(until));
    return reached ? MessageStatus.delivered : MessageStatus.sent;
  }
}
