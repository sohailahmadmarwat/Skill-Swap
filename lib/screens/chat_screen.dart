import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/conversation.dart';
import '../models/message.dart';
import '../models/student.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../widgets/user_avatar.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.requestId, this.firestoreService});

  final String? requestId;
  final CloudFirestoreService? firestoreService;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatData {
  const _ChatData({
    required this.conversation,
    required this.currentUid,
    required this.otherUid,
    required this.otherProfile,
  });

  final Conversation conversation;
  final String currentUid;
  final String otherUid;
  final Future<Student?> otherProfile;
}

class _ChatScreenState extends State<ChatScreen> {
  late final CloudFirestoreService _service =
      widget.firestoreService ?? CloudFirestoreService();
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late Future<_ChatData> _chatFuture;
  Stream<List<ConversationMessage>>? _messagesStream;
  bool _sending = false;
  String? _sendFailure;
  String? _pendingMessageId;
  String? _pendingMessageText;
  String? _lastScrolledMessageId;

  @override
  void initState() {
    super.initState();
    _chatFuture = _loadChat();
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<_ChatData> _loadChat() async {
    final requestId = widget.requestId;
    if (requestId == null || requestId.trim().isEmpty) {
      throw StateError('A swap request ID is required to open a chat.');
    }

    final conversation = await _service.ensureConversationForAcceptedRequest(
      requestId,
    );
    final currentUid = _service.currentUserUid;
    if (currentUid == null ||
        !conversation.participantUids.contains(currentUid)) {
      throw StateError('Only conversation participants can open this chat.');
    }
    final otherUid = conversation.participantUids.firstWhere(
      (uid) => uid != currentUid,
    );
    _messagesStream = _service.watchMessages(conversation.requestId);

    return _ChatData(
      conversation: conversation,
      currentUid: currentUid,
      otherUid: otherUid,
      otherProfile: _service.getPublicProfile(otherUid),
    );
  }

  void _retryChat() {
    setState(() {
      _messagesStream = null;
      _lastScrolledMessageId = null;
      _chatFuture = _loadChat();
    });
  }

  String _openError(Object error) {
    if (error is FirebaseException) {
      return error.code == 'permission-denied' ||
              error.code == 'unauthenticated'
          ? 'Sign in as a participant in an accepted request to open this chat.'
          : 'Could not open this chat (${error.code}). Check your connection.';
    }
    return 'Chat is available only to participants in an accepted swap request.';
  }

  String _messageError(Object error) {
    if (error is FirebaseException) {
      return error.code == 'permission-denied' ||
              error.code == 'unauthenticated'
          ? 'You no longer have permission to read this conversation.'
          : 'Could not load messages (${error.code}). Check your connection.';
    }
    return 'Could not load messages. Please retry.';
  }

  String _sendError(Object error) {
    if (error is FirebaseException) {
      return error.code == 'permission-denied' ||
              error.code == 'unauthenticated'
          ? 'You are not allowed to send messages in this conversation.'
          : 'Message was not sent (${error.code}). Check your connection and retry.';
    }
    return 'Message was not sent. Please retry.';
  }

  Future<void> _sendMessage(String requestId) async {
    final text = _textController.text.trim();
    if (_sending || text.isEmpty) return;
    if (text.length > ConversationMessage.maxTextLength) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Messages can be up to 2,000 characters.'),
        ),
      );
      return;
    }

    setState(() => _sending = true);
    try {
      if (_pendingMessageText != text) {
        _pendingMessageId = _service.generateMessageId(requestId: requestId);
        _pendingMessageText = text;
      }

      await _service.sendMessage(
        requestId: requestId,
        messageId: _pendingMessageId!,
        text: text,
      );
      if (!mounted) return;
      _textController.clear();
      setState(() {
        _sendFailure = null;
        _pendingMessageId = null;
        _pendingMessageText = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _sendFailure = _sendError(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _handleDraftChanged(String value) {
    final text = value.trim();
    if (_pendingMessageText != null && text != _pendingMessageText) {
      _pendingMessageId = null;
      _pendingMessageText = null;
      _sendFailure = null;
    }
    setState(() {});
  }

  void _keepLatestVisible(List<ConversationMessage> messages) {
    if (messages.isEmpty) return;
    final latestId = messages.last.id;
    if (latestId == _lastScrolledMessageId) return;
    _lastScrolledMessageId = latestId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _timeLabel(DateTime value) {
    final local = value.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${local.hour >= 12 ? 'PM' : 'AM'}';
  }

  Widget _stateMessage({
    required IconData icon,
    required String message,
    VoidCallback? onRetry,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.textMuted, size: 38),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ChatData>(
      future: _chatFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(title: const Text('Chat unavailable')),
            body: _stateMessage(
              icon: Icons.lock_outline,
              message: _openError(snapshot.error!),
              onRetry: _retryChat,
            ),
          );
        }
        if (!snapshot.hasData) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(title: const Text('Chat')),
            body: const Center(
              child: CircularProgressIndicator(color: AppColors.accentCyan),
            ),
          );
        }

        return _buildChat(snapshot.data!);
      },
    );
  }

  Widget _buildChat(_ChatData data) {
    return FutureBuilder<Student?>(
      future: data.otherProfile,
      builder: (context, profileSnapshot) {
        final student = profileSnapshot.data;
        final partnerName =
            student?.name ??
            (profileSnapshot.hasError
                ? 'Student unavailable'
                : 'Loading student...');

        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: const Color(0xFF131230),
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
            titleSpacing: 0,
            title: Row(
              children: [
                UserAvatar(
                  name: partnerName,
                  image: student?.image,
                  radius: 19,
                  showGlow: true,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    partnerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            actions: student == null
                ? null
                : [
                    IconButton(
                      tooltip: 'Schedule session',
                      icon: const Icon(
                        Icons.videocam_outlined,
                        color: Colors.white,
                      ),
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/schedule',
                        arguments: data.conversation.requestId,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Rate student',
                      icon: const Icon(
                        Icons.star_outline_rounded,
                        color: AppColors.accentGold,
                      ),
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/rating',
                        arguments: student,
                      ),
                    ),
                  ],
          ),
          body: Column(
            children: [
              Expanded(child: _buildMessageList(data)),
              _buildComposer(data.conversation.requestId),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMessageList(_ChatData data) {
    final stream = _messagesStream;
    if (stream == null) {
      return _stateMessage(
        icon: Icons.error_outline,
        message: 'Could not start the message stream.',
        onRetry: _retryChat,
      );
    }

    return StreamBuilder<List<ConversationMessage>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _stateMessage(
            icon: Icons.error_outline,
            message: _messageError(snapshot.error!),
            onRetry: _retryChat,
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: AppColors.accentCyan),
          );
        }

        final messages = snapshot.data ?? const <ConversationMessage>[];
        if (messages.isEmpty) {
          return _stateMessage(
            icon: Icons.chat_bubble_outline,
            message:
                'No messages yet. Send a message to start the conversation.',
          );
        }
        _keepLatestVisible(messages);

        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          itemCount: messages.length,
          itemBuilder: (context, index) {
            final message = messages[index];
            final isMine = message.senderUid == data.currentUid;
            return _buildMessageBubble(message, isMine);
          },
        );
      },
    );
  }

  Widget _buildMessageBubble(ConversationMessage message, bool isMine) {
    return Align(
      key: ValueKey(
        'chat-message-${isMine ? 'sent' : 'received'}-${message.id}',
      ),
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.76,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          gradient: isMine ? AppColors.primaryGradient : null,
          color: isMine ? null : const Color(0xFF1C1B3E),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isMine ? 16 : 4),
            bottomRight: Radius.circular(isMine ? 4 : 16),
          ),
          border: Border.all(
            color: isMine ? Colors.transparent : AppColors.cardBorder,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: isMine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Text(
              message.text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _timeLabel(message.createdAt),
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 10,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComposer(String requestId) {
    final canSend = !_sending && _textController.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: const BoxDecoration(
        color: Color(0xFF131230),
        border: Border(top: BorderSide(color: AppColors.cardBorder, width: 1)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_sendFailure != null)
              Padding(
                padding: const EdgeInsets.only(left: 12, right: 4, bottom: 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: AppColors.accentPink,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _sendFailure!,
                        style: const TextStyle(
                          color: AppColors.accentPink,
                          fontSize: 12,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('chatRetrySendButton'),
                      onPressed: canSend ? () => _sendMessage(requestId) : null,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Attachments are not available',
                  icon: const Icon(
                    Icons.attach_file_rounded,
                    color: AppColors.textMuted,
                  ),
                  onPressed: null,
                ),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF1B1A40),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: TextField(
                      key: const ValueKey('chatMessageInput'),
                      controller: _textController,
                      enabled: !_sending,
                      maxLength: ConversationMessage.maxTextLength,
                      buildCounter:
                          (
                            context, {
                            required currentLength,
                            required isFocused,
                            maxLength,
                          }) => null,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: const InputDecoration(
                        hintText: 'Type a message...',
                        hintStyle: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13,
                        ),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                      onChanged: _handleDraftChanged,
                      onSubmitted: (_) {
                        if (canSend) _sendMessage(requestId);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: canSend ? AppColors.primaryGradient : null,
                    color: canSend ? null : AppColors.cardBorder,
                    shape: BoxShape.circle,
                    boxShadow: canSend
                        ? [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.5),
                              blurRadius: 10,
                            ),
                          ]
                        : null,
                  ),
                  child: IconButton(
                    key: const ValueKey('chatSendButton'),
                    tooltip: 'Send message',
                    onPressed: canSend ? () => _sendMessage(requestId) : null,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.send_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
