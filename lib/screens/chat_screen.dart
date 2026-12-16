import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/chat_attachment.dart';
import '../models/conversation.dart';
import '../models/message.dart';
import '../models/student.dart';
import '../services/chat_media_service.dart';
import '../services/cloud_firestore_services.dart';
import '../services/voice_recorder.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';
import '../widgets/chat_attachments.dart';
import '../widgets/safety_actions.dart';
import '../widgets/user_avatar.dart';
import 'call_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.requestId,
    this.firestoreService,
    this.mediaService,
    this.voiceRecorder,
  });

  final String? requestId;
  final CloudFirestoreService? firestoreService;
  final ChatMediaService? mediaService;
  final VoiceRecorder? voiceRecorder;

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

  late final ChatMediaService _media =
      widget.mediaService ?? ChatMediaService();
  VoiceRecorder? _recorder;
  Timer? _recordingTimer;
  DateTime? _recordingSince;
  bool _recorderBusy = false;

  /// The attachment being sent, kept after a failure so Retry can resend it.
  OutgoingMedia? _outgoing;
  String? _outgoingId;
  ChatAttachment? _uploaded;
  ChatUpload? _upload;
  double _progress = 0;
  String? _attachmentError;

  @override
  void initState() {
    super.initState();
    _chatFuture = _loadChat();
  }

  @override
  void dispose() {
    _recordingTimer?.cancel();
    final recorder = _recorder;
    if (recorder != null) {
      unawaited(
        recorder
            .cancel()
            .then((_) => recorder.dispose())
            .catchError((Object error) => debugPrint('Recorder: $error')),
      );
    }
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
      // File storage is missing, full or not set up: retrying cannot help.
      const storageUnavailable = {
        'object-not-found',
        'bucket-not-found',
        'project-not-found',
        'quota-exceeded',
      };
      if (storageUnavailable.contains(error.code)) {
        debugPrint('File storage unavailable: $error');
        return 'Files cannot be sent right now. You can still send text messages.';
      }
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

  Future<void> _attach(String requestId) async {
    final media = await pickChatMedia(context);
    if (media != null && mounted) await _sendMedia(requestId, media);
  }

  Future<void> _sendMedia(String requestId, OutgoingMedia media) {
    _outgoing = media;
    _outgoingId = _service.generateMessageId(requestId: requestId);
    _uploaded = null;
    return _sendOutgoing(requestId);
  }

  Future<void> _sendOutgoing(String requestId) async {
    final media = _outgoing;
    final messageId = _outgoingId;
    if (media == null || messageId == null) return;
    setState(() {
      _attachmentError = null;
      _progress = 0;
    });
    StreamSubscription<double>? progress;
    try {
      // After a failure, only the part that failed is repeated.
      var attachment = _uploaded;
      if (attachment == null) {
        final upload = _media.upload(
          requestId: requestId,
          messageId: messageId,
          media: media,
        );
        setState(() => _upload = upload);
        progress = upload.progress.listen((value) {
          if (mounted) setState(() => _progress = value);
        }, onError: (_) {});
        attachment = await upload.done;
        _uploaded = attachment;
        if (mounted) setState(() => _upload = null);
      }
      await _service.sendAttachment(
        requestId: requestId,
        messageId: messageId,
        attachment: attachment,
      );
      if (mounted) _clearOutgoing();
    } catch (error) {
      if (!mounted) return;
      if (error is FirebaseException && error.code == 'canceled') {
        _clearOutgoing();
        return;
      }
      if (_uploaded == null) {
        // The file may have arrived even though the reply was lost. Sent files
        // cannot be replaced, so the next try uses a new name.
        _outgoingId = _service.generateMessageId(requestId: requestId);
      }
      setState(() {
        _upload = null;
        _attachmentError = error is FirebaseException
            ? _sendError(error)
            : friendlyError(error, action: 'send this');
      });
    } finally {
      await progress?.cancel();
    }
  }

  void _clearOutgoing() => setState(() {
    _outgoing = null;
    _outgoingId = null;
    _uploaded = null;
    _upload = null;
    _attachmentError = null;
  });

  Future<void> _startRecording(String requestId) async {
    if (_recorderBusy) return;
    _recorderBusy = true;
    try {
      final recorder = _recorder ??=
          widget.voiceRecorder ?? DeviceVoiceRecorder();
      await recorder.start();
      if (!mounted) return;
      setState(() => _recordingSince = DateTime.now());
      _recordingTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (!mounted) return;
        if (_recordingLength >= ChatAttachment.maxVoiceLength) {
          unawaited(_finishRecording(requestId));
        } else {
          setState(() {});
        }
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is MicrophoneDenied
                ? 'SkillSwap needs your microphone. Allow it in your device or '
                      'browser settings, then try again.'
                : 'Could not start recording. Check that no other app is '
                      'using the microphone, then try again.',
          ),
        ),
      );
    } finally {
      _recorderBusy = false;
    }
  }

  Duration get _recordingLength {
    final since = _recordingSince;
    return since == null ? Duration.zero : DateTime.now().difference(since);
  }

  Future<void> _finishRecording(String requestId, {bool send = true}) async {
    final recorder = _recorder;
    if (_recorderBusy || recorder == null || _recordingSince == null) return;
    _recorderBusy = true;
    final length = _recordingLength;
    _recordingTimer?.cancel();
    setState(() => _recordingSince = null);
    OutgoingMedia? media;
    try {
      if (send) {
        media = await recorder.stop(length);
      } else {
        await recorder.cancel();
      }
    } catch (error) {
      debugPrint('Recording failed: $error');
      if (mounted && send) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The recording was not saved. Please try again.'),
          ),
        );
      }
    } finally {
      _recorderBusy = false;
    }
    if (media != null && mounted) await _sendMedia(requestId, media);
  }

  Widget _buildRecordingBar(String requestId) => Row(
    children: [
      TextButton.icon(
        key: const ValueKey('cancelVoiceButton'),
        onPressed: () => _finishRecording(requestId, send: false),
        style: TextButton.styleFrom(foregroundColor: AppColors.accentPink),
        icon: const Icon(Icons.delete_outline_rounded, size: 20),
        label: const Text('Cancel'),
      ),
      Expanded(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.fiber_manual_record_rounded,
              color: AppColors.accentPink,
              size: 16,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Recording ${formatLength(_recordingLength)}',
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
      ElevatedButton.icon(
        key: const ValueKey('sendVoiceButton'),
        onPressed: () => _finishRecording(requestId),
        icon: const Icon(Icons.send_rounded, size: 18),
        label: const Text('Send'),
      ),
    ],
  );

  Widget _buildOutgoingStatus(String requestId) {
    final media = _outgoing!;
    final error = _attachmentError;
    final name = switch (media.kind) {
      AttachmentKind.file => media.name,
      AttachmentKind.image => 'photo',
      AttachmentKind.video => 'video',
      AttachmentKind.voice => 'voice message',
    };
    return Padding(
      padding: const EdgeInsets.only(left: 12, bottom: 8),
      child: Row(
        children: [
          Icon(
            error == null ? Icons.upload_rounded : Icons.error_outline,
            color: error == null ? AppColors.accentCyan : AppColors.accentPink,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  error ?? 'Sending $name...',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: error == null ? Colors.white : AppColors.accentPink,
                    fontSize: 12.5,
                  ),
                ),
                if (error == null) ...[
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: _upload == null ? null : _progress,
                    color: AppColors.accentCyan,
                    semanticsLabel: 'Sending $name',
                  ),
                ],
              ],
            ),
          ),
          if (error != null)
            TextButton(
              key: const ValueKey('retryAttachmentButton'),
              onPressed: () => _sendOutgoing(requestId),
              child: const Text('Retry'),
            ),
          if (error != null)
            TextButton(onPressed: _clearOutgoing, child: const Text('Discard'))
          else if (_upload != null)
            TextButton(
              key: const ValueKey('cancelUploadButton'),
              onPressed: () => _upload?.cancel(),
              child: const Text('Cancel'),
            ),
        ],
      ),
    );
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
              tooltip: 'Back',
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
                      key: const ValueKey('chatCallButton'),
                      tooltip: 'Call $partnerName',
                      icon: const Icon(
                        Icons.call_outlined,
                        color: Colors.white,
                      ),
                      onPressed: () => showCallOptions(
                        context,
                        requestId: data.conversation.requestId,
                        peerUid: data.otherUid,
                        peerName: partnerName,
                        peerImage: student.image,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Schedule session',
                      icon: const Icon(
                        Icons.event_available_outlined,
                        color: Colors.white,
                      ),
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/schedule',
                        arguments: data.conversation.requestId,
                      ),
                    ),
                    PopupMenuButton<String>(
                      key: const ValueKey('chatMoreMenu'),
                      tooltip: 'More options',
                      color: AppColors.surface,
                      icon: const Icon(Icons.more_vert, color: Colors.white),
                      onSelected: (action) {
                        switch (action) {
                          case 'rate':
                            Navigator.pushNamed(
                              context,
                              '/schedule',
                              arguments: data.conversation.requestId,
                            );
                          case 'report':
                            SafetyActions.report(context, student);
                          case 'block':
                            SafetyActions.block(context, student).then((
                              blocked,
                            ) {
                              if (blocked && context.mounted) {
                                Navigator.pop(context);
                              }
                            });
                        }
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: 'rate',
                          child: ListTile(
                            leading: Icon(
                              Icons.star_outline_rounded,
                              color: AppColors.accentGold,
                            ),
                            title: Text('Rate sessions'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'report',
                          child: ListTile(
                            leading: Icon(Icons.flag_outlined),
                            title: Text('Report'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'block',
                          child: ListTile(
                            leading: Icon(Icons.block_rounded),
                            title: Text('Block'),
                          ),
                        ),
                      ],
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
            if (message.attachment case final attachment?)
              AttachmentView(
                key: ValueKey('attachment-${message.id}'),
                attachment: attachment,
                media: _media,
              ),
            if (message.text.isNotEmpty)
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
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComposer(String requestId) {
    final hasText = _textController.text.trim().isNotEmpty;
    final canSend = !_sending && hasText;
    // One attachment at a time.
    final canAttach = _outgoing == null;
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
            if (_outgoing != null) _buildOutgoingStatus(requestId),
            if (_recordingSince != null)
              _buildRecordingBar(requestId)
            else
              Row(
                children: [
                  IconButton(
                    key: const ValueKey('chatAttachButton'),
                    tooltip: 'Send a photo, video or document',
                    onPressed: canAttach ? () => _attach(requestId) : null,
                    color: AppColors.accentCyan,
                    icon: const Icon(
                      Icons.add_circle_outline_rounded,
                      size: 26,
                    ),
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
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                        ),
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
                    width: 48,
                    height: 48,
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
                    child: !hasText && !_sending
                        ? IconButton(
                            key: const ValueKey('chatVoiceButton'),
                            tooltip: 'Record a voice message',
                            onPressed: canAttach
                                ? () => _startRecording(requestId)
                                : null,
                            icon: const Icon(
                              Icons.mic_none_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          )
                        : IconButton(
                            key: const ValueKey('chatSendButton'),
                            tooltip: 'Send message',
                            onPressed: canSend
                                ? () => _sendMessage(requestId)
                                : null,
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
