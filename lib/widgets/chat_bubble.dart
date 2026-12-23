import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/chat_attachment.dart';
import '../models/message.dart';
import '../services/chat_media_service.dart';
import '../theme/colors.dart';
import '../utils/dates.dart';
import 'chat_attachments.dart';
import 'message_ticks.dart';

/// One message: sent on the right, received on the left, with the time and
/// the read ticks inside.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.isMine,
    required this.status,
    required this.partnerName,
    required this.media,
    this.startsGroup = true,
    this.onCallBack,
  });

  final ConversationMessage message;
  final bool isMine;

  /// Sending, sent, delivered or read. Shown as ticks on own messages.
  final MessageStatus status;
  final String partnerName;
  final ChatMediaService media;

  /// Only the first of several messages in a row gets the pointed corner.
  final bool startsGroup;
  final VoidCallback? onCallBack;

  static Color get _timeColor => AppColors.textPrimary.withValues(alpha: 0.85);

  /// The time and, on your own messages, the ticks.
  Widget _time() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      // Time
      Text(
        clockTime(message.createdAt),
        style: TextStyle(color: _timeColor, fontSize: 11, height: 1.4),
      ),
      if (isMine && message.call == null) ...[
        const SizedBox(width: 3),
        // Ticks: sending, sent, delivered or read
        MessageTicks(status, color: _timeColor),
      ],
    ],
  );

  /// A call in the chat: icon, kind of call and how long it took.
  Widget _call(CallEntry call) {
    // The caller did not miss anything: nobody answered.
    final noAnswer = isMine && call.missed;
    final label = noAnswer
        ? '${call.video ? 'Video' : 'Voice'} call'
        : call.label;
    final detail = noAnswer
        ? 'No answer'
        : call.length > Duration.zero
        ? formatLength(call.length)
        : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Phone or camera icon; a different one for a missed call
        Icon(
          call.missed
              ? Icons.phone_missed_rounded
              : call.video
              ? Icons.videocam_outlined
              : Icons.call_outlined,
          color: call.missed ? AppColors.error : AppColors.textPrimary,
          size: 22,
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // "Voice call", "Video call" or "Missed ..."
              Text(
                label,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              // Length, or "No answer"
              if (detail != null)
                Text(detail, style: TextStyle(color: _timeColor, fontSize: 12)),
            ],
          ),
        ),
        if (call.missed && !isMine && onCallBack != null) ...[
          const SizedBox(width: 6),
          // "Call back" button on a missed call
          TextButton(
            key: ValueKey('callBack-${message.id}'),
            onPressed: onCallBack,
            child: const Text('Call back'),
          ),
        ],
      ],
    );
  }

  /// Draws the bubble.
  @override
  Widget build(BuildContext context) {
    final attachment = message.attachment;
    final call = message.call;
    final reply = message.replyTo;
    final isPicture =
        attachment?.kind == AttachmentKind.image ||
        attachment?.kind == AttachmentKind.video;
    const round = Radius.circular(16);
    final tail = startsGroup ? const Radius.circular(4) : round;
    final width = MediaQuery.sizeOf(context).width;
    // Right side for your messages, left side for the others
    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      // The coloured bubble
      child: Container(
        margin: EdgeInsets.only(top: startsGroup ? 8 : 2),
        constraints: BoxConstraints(maxWidth: math.min(width * 0.8, 480)),
        padding: isPicture
            ? const EdgeInsets.all(4)
            : const EdgeInsets.fromLTRB(12, 7, 10, 6),
        decoration: BoxDecoration(
          color: isMine ? AppColors.sentBubble : AppColors.surface,
          borderRadius: BorderRadius.only(
            topLeft: isMine ? round : tail,
            topRight: isMine ? tail : round,
            bottomLeft: round,
            bottomRight: round,
          ),
        ),
        child: IntrinsicWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (reply != null) ...[
                // The message this one answers
                QuotedMessage(
                  reply: reply,
                  name: _authorOf(reply),
                  color: AppColors.background.withValues(alpha: 0.35),
                ),
                const SizedBox(height: 5),
              ],
              if (attachment != null)
                // Photo, video, voice message or document
                AttachmentView(
                  key: ValueKey('attachment-${message.id}'),
                  attachment: attachment,
                  media: media,
                ),
              if (call != null) _call(call),
              if (message.text.isEmpty)
                // No text: only the time
                Padding(
                  padding: isPicture
                      ? const EdgeInsets.fromLTRB(6, 3, 6, 1)
                      : EdgeInsets.zero,
                  child: Align(
                    alignment: Alignment.centerRight,
                    widthFactor: 1,
                    child: _time(),
                  ),
                )
              else
                // Text with the time in the bottom corner
                Stack(
                  children: [
                    Text.rich(
                      TextSpan(
                        text: message.text,
                        children: [
                          // Keeps room for the time at the end of the text.
                          WidgetSpan(
                            child: SizedBox(
                              width: MediaQuery.textScalerOf(
                                context,
                              ).scale(isMine ? 82 : 62),
                              height: 1,
                            ),
                          ),
                        ],
                      ),
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14.5,
                        height: 1.35,
                      ),
                    ),
                    Positioned(right: 0, bottom: 0, child: _time()),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _authorOf(MessageReply reply) {
    final sameAuthor = reply.senderUid == message.senderUid;
    return sameAuthor == isMine ? 'You' : partnerName;
  }
}

/// The message being answered, above the answer or above the text field.
class QuotedMessage extends StatelessWidget {
  const QuotedMessage({
    super.key,
    required this.reply,
    required this.name,
    required this.color,
  });

  final MessageReply reply;
  final String name;
  final Color color;

  /// Draws the quote.
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
    decoration: BoxDecoration(
      color: color,
      border: Border(left: BorderSide(color: AppColors.accent, width: 3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Who wrote it
        Text(
          name,
          style: TextStyle(
            color: AppColors.accent,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        // The quoted text
        Text(
          reply.text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
        ),
      ],
    ),
  );
}

/// "Today", "Yesterday" or a date between messages.
class DayChip extends StatelessWidget {
  const DayChip(this.day, {super.key});

  final DateTime day;

  /// Draws the label.
  @override
  Widget build(BuildContext context) => Center(
    // Rounded label in the middle
    child: Container(
      margin: const EdgeInsets.only(top: 14, bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        dayLabel(day),
        style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
      ),
    ),
  );
}

/// Drag a message to the right to answer it.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({super.key, required this.child, required this.onReply});

  final Widget child;
  final VoidCallback? onReply;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> {
  static const _needed = 52.0;
  double _drag = 0;

  void _move(DragUpdateDetails details) {
    final next = (_drag + details.delta.dx).clamp(0.0, 72.0);
    if (_drag < _needed && next >= _needed) HapticFeedback.selectionClick();
    setState(() => _drag = next);
  }

  void _end({bool cancelled = false}) {
    final reply = !cancelled && _drag >= _needed;
    setState(() => _drag = 0);
    if (reply) widget.onReply?.call();
  }

  /// Draws the message and moves it along with the finger.
  @override
  Widget build(BuildContext context) {
    if (widget.onReply == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _move,
      onHorizontalDragEnd: (_) => _end(),
      onHorizontalDragCancel: () => _end(cancelled: true),
      // Screen readers use the long-press menu for this.
      excludeFromSemantics: true,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_drag > 8)
            // Reply arrow that appears while sliding
            Opacity(
              opacity: (_drag / _needed).clamp(0.0, 1.0),
              child: Icon(Icons.reply_rounded, color: AppColors.accent),
            ),
          // The message, moved to the right
          AnimatedContainer(
            duration: Duration(milliseconds: _drag == 0 ? 160 : 0),
            transform: Matrix4.translationValues(_drag, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// Faint drawings behind the messages.
class ChatBackground extends StatelessWidget {
  const ChatBackground({super.key, required this.child});

  final Widget child;

  /// Draws the pattern with the messages on top.
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // The pattern
      const RepaintBoundary(child: CustomPaint(painter: _DoodlePainter())),
      child,
    ],
  );
}

/// Paints the small faint icons of the background.
class _DoodlePainter extends CustomPainter {
  const _DoodlePainter();

  static const _icons = [
    Icons.menu_book_outlined,
    Icons.music_note_outlined,
    Icons.code_rounded,
    Icons.brush_outlined,
    Icons.lightbulb_outline_rounded,
    Icons.language_rounded,
    Icons.sports_basketball_outlined,
    Icons.calculate_outlined,
    Icons.handshake_outlined,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const step = 74.0;
    final drawings = [
      for (final icon in _icons)
        TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(
              fontFamily: icon.fontFamily,
              fontSize: 26,
              color: AppColors.textPrimary.withValues(alpha: 0.05),
            ),
          ),
        )..layout(),
    ];
    var row = 0;
    for (var y = 18.0; y < size.height; y += step, row++) {
      var column = 0;
      for (
        var x = row.isEven ? 14.0 : 50.0;
        x < size.width;
        x += step, column++
      ) {
        canvas
          ..save()
          ..translate(x, y)
          ..rotate(((row * 5 + column * 3) % 7 - 3) * 0.14);
        drawings[(row * 4 + column) % drawings.length].paint(
          canvas,
          Offset.zero,
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_DoodlePainter oldDelegate) => false;
}
