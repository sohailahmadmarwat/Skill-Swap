import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/chat_attachment.dart';
import '../models/conversation.dart';
import '../models/message.dart';
import '../models/student.dart';
import '../models/swap_request.dart';
import '../services/app_activity.dart';
import '../services/chat_media_service.dart';
import '../services/cloud_firestore_services.dart';
import '../services/presence.dart';
import '../services/voice_recorder.dart';
import '../theme/colors.dart';
import '../utils/dates.dart';
import '../utils/friendly_errors.dart';
import '../widgets/activity_listener.dart';
import '../widgets/chat_attachments.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/chat_mic_button.dart';
import '../widgets/emoji_panel.dart' deferred as emoji;
import '../widgets/message_ticks.dart';
import '../widgets/safety_actions.dart';
import '../widgets/user_avatar.dart';
import 'call_screen.dart';
import 'rating_screen.dart';

/// One chat between two students: messages, attachments, voice and calls.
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

  /// Messages on their way, oldest first, for each student and chat. They show
  /// at once, and stay here if the chat is closed before a slow connection
  /// delivers them.
  @visibleForTesting
  static final Map<String, List<ConversationMessage>> unsent = {};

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

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  late final CloudFirestoreService _service =
      widget.firestoreService ?? CloudFirestoreService();
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late Future<_ChatData> _chatFuture;
  final FocusNode _inputFocus = FocusNode();

  // Everything loaded so far, so nothing disappears when new messages push
  // older ones out of the live part.
  final Map<String, ConversationMessage> _messages = {};
  StreamSubscription<List<ConversationMessage>>? _messagesSubscription;
  bool _messagesLoaded = false;
  Object? _messagesError;
  bool _hasOlder = false;
  bool _loadingOlder = false;

  Conversation? _conversation;
  StreamSubscription<Conversation?>? _conversationSubscription;
  PresenceValue? _presence;
  StreamSubscription<PresenceValue?>? _presenceSubscription;
  final DeliveryTracker _delivery = DeliveryTracker();
  Timer? _presenceTimer;
  bool _markingRead = false;
  bool _visible = false;

  MessageReply? _replyTo;
  bool _showEmoji = false;

  /// The website downloads the emoji list only when it is first opened.
  Future<void>? _emojiLoaded;
  bool _farFromLatest = false;

  late final List<ConversationMessage> _queue = ChatScreen.unsent.putIfAbsent(
    '${_service.currentUserUid}/${widget.requestId}',
    () => [],
  );
  bool _sending = false;
  String? _sendFailure;

  late final ChatMediaService _media =
      widget.mediaService ?? ChatMediaService();
  VoiceRecorder? _recorder;
  Timer? _recordingTimer;
  DateTime? _recordingSince;
  bool _recorderBusy = false;

  /// True while the microphone is held down, instead of tapped once.
  bool _holdingMic = false;
  bool _slideToCancel = false;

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
    WidgetsBinding.instance.addObserver(this);
    AppActivity.instance.addListener(_onActivity);
    _scrollController.addListener(_onScroll);
    _inputFocus.addListener(() {
      if (_inputFocus.hasFocus && _showEmoji) {
        setState(() => _showEmoji = false);
      }
    });
    _clearedAt = AppActivity.instance.chatClearedAt(widget.requestId);
    _chatFuture = _loadChat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Runs again whenever another screen covers this one or goes away.
    _visible = ModalRoute.of(context)?.isCurrent ?? true;
    if (_visible) {
      AppActivity.instance.openChatId = widget.requestId;
      unawaited(_markRead());
    } else {
      _leaveChat();
    }
  }

  /// Messages up to this moment were deleted by this student.
  DateTime? _clearedAt;

  void _onActivity() {
    final clearedAt = AppActivity.instance.chatClearedAt(widget.requestId);
    if (mounted && clearedAt != _clearedAt) {
      setState(() => _clearedAt = clearedAt);
    }
  }

  bool _isDeleted(ConversationMessage message) {
    final clearedAt = _clearedAt;
    return clearedAt != null && !message.createdAt.isAfter(clearedAt);
  }

  void _leaveChat() {
    if (AppActivity.instance.openChatId == widget.requestId) {
      AppActivity.instance.openChatId = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_markRead());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppActivity.instance.removeListener(_onActivity);
    _leaveChat();
    _stopListening();
    _presenceTimer?.cancel();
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
    _inputFocus.dispose();
    super.dispose();
  }

  Future<_ChatData> _loadChat() async {
    final requestId = widget.requestId;
    if (requestId == null || requestId.trim().isEmpty) {
      throw StateError('A swap request ID is required to open a chat.');
    }

    final conversation =
        AppActivity.instance.conversation(requestId) ??
        await _service.ensureConversationForAcceptedRequest(requestId);
    final currentUid = _service.currentUserUid;
    if (currentUid == null ||
        !conversation.participantUids.contains(currentUid)) {
      throw StateError('Only conversation participants can open this chat.');
    }
    final otherUid = conversation.participantUids.firstWhere(
      (uid) => uid != currentUid,
    );
    if (mounted) {
      _listen(conversation, otherUid);
      unawaited(_sendQueue(requestId));
    }

    return _ChatData(
      conversation: conversation,
      currentUid: currentUid,
      otherUid: otherUid,
      otherProfile: _service.getPublicProfile(otherUid),
    );
  }

  void _stopListening() {
    unawaited(_messagesSubscription?.cancel());
    unawaited(_conversationSubscription?.cancel());
    unawaited(_presenceSubscription?.cancel());
  }

  void _listen(Conversation conversation, String otherUid) {
    _stopListening();
    final requestId = conversation.requestId;
    _conversation = conversation;
    _messagesSubscription = _service
        .watchMessages(requestId)
        .listen(
          (messages) {
            if (!mounted) return;
            setState(() {
              if (!_messagesLoaded) {
                _hasOlder =
                    messages.length == CloudFirestoreService.messagePageSize;
              }
              _messagesLoaded = true;
              _messagesError = null;
              for (final message in messages) {
                _messages[message.id] = message;
              }
            });
            unawaited(_markRead());
          },
          onError: (Object error) {
            if (mounted) setState(() => _messagesError = error);
          },
        );
    // Ticks and last seen are extras: the chat works without them.
    _conversationSubscription = _service.watchConversation(requestId).listen((
      value,
    ) {
      if (!mounted || value == null) return;
      setState(() => _conversation = value);
      unawaited(_markRead());
    }, onError: (Object error) => debugPrint('Read ticks: $error'));
    _presenceSubscription = _service.watchPresence(otherUid).listen((value) {
      if (!mounted) return;
      setState(() {
        _presence = value;
        _delivery.update(value);
      });
    }, onError: (Object error) => debugPrint('Last seen: $error'));
    _presenceTimer ??= Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _presence != null) {
        setState(() => _delivery.update(_presence));
      }
    });
  }

  /// Only messages that were on the screen count as read.
  Future<void> _markRead() async {
    final conversation = _conversation;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (_markingRead ||
        conversation == null ||
        !_visible ||
        !_messagesLoaded ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed) ||
        conversation.unreadFor(_service.currentUserUid) == 0) {
      return;
    }
    _markingRead = true;
    try {
      await _service.markConversationRead(conversation.requestId);
    } catch (error) {
      debugPrint('Chat not marked as read: $error');
    } finally {
      _markingRead = false;
    }
  }

  void _onScroll() {
    final position = _scrollController.position;
    if (position.extentAfter < 500) unawaited(_loadOlder());
    final far = position.pixels > 500;
    if (far != _farFromLatest) setState(() => _farFromLatest = far);
  }

  Future<void> _loadOlder() async {
    final requestId = widget.requestId;
    if (_loadingOlder || !_canLoadOlder || requestId == null) return;
    _loadingOlder = true;
    try {
      final older = await _service.getOlderMessages(
        requestId,
        _sorted.last.createdAt,
      );
      if (!mounted) return;
      setState(() {
        for (final message in older) {
          _messages[message.id] = message;
        }
        _hasOlder = older.length == CloudFirestoreService.messagePageSize;
      });
    } catch (error) {
      debugPrint('Older messages not loaded: $error');
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                friendlyError(error, action: 'load older messages'),
              ),
            ),
          );
      }
    } finally {
      _loadingOlder = false;
    }
  }

  /// Nothing older than a deleted message is worth loading.
  bool get _canLoadOlder => _hasOlder && !_messages.values.any(_isDeleted);

  /// Newest first, without the ones this student deleted.
  List<ConversationMessage> get _sorted => [
    ..._queue.reversed.where((item) => !_messages.containsKey(item.id)),
    ..._messages.values.where((item) => !_isDeleted(item)).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
  ];

  void _retryChat() {
    setState(() {
      _messagesLoaded = false;
      _messagesError = null;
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
    if (text.isEmpty) return;
    if (text.length > ConversationMessage.maxTextLength) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Messages can be up to 2,000 characters.'),
        ),
      );
      return;
    }

    _textController.clear();
    setState(() {
      _queue.add(
        ConversationMessage(
          id: _service.generateMessageId(requestId: requestId),
          senderUid: _service.currentUserUid!,
          text: text,
          createdAt: DateTime.now().toUtc(),
          replyTo: _replyTo,
        ),
      );
      _replyTo = null;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    await _sendQueue(requestId);
  }

  /// One at a time, so messages arrive in the order they were written.
  Future<void> _sendQueue(String requestId) async {
    if (_sending || _queue.isEmpty) return;
    setState(() {
      _sending = true;
      _sendFailure = null;
    });
    try {
      while (_queue.isNotEmpty) {
        final message = _queue.first;
        await _service.sendMessage(
          requestId: requestId,
          messageId: message.id,
          text: message.text,
          replyTo: message.replyTo,
        );
        _queue.remove(message);
        // Until the live copy arrives with the server's time.
        _messages.putIfAbsent(message.id, () => message);
        if (mounted) setState(() {});
      }
    } catch (error) {
      if (mounted) {
        setState(() => _sendFailure = _sendError(error));
      } else {
        appMessengerKey.currentState?.showSnackBar(
          const SnackBar(
            content: Text(
              'A message was not sent. Open the chat to try again.',
            ),
          ),
        );
      }
    } finally {
      _sending = false;
      if (mounted) setState(() {});
    }
  }

  void _discardUnsent() => setState(() {
    _queue.clear();
    _sendFailure = null;
  });

  Future<void> _attach(String requestId, {bool camera = false}) async {
    final media = await pickChatMedia(context, camera: camera);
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
      final hold = _holdingMic;
      await recorder.start();
      if (!mounted) return;
      if (hold && !_holdingMic) {
        // Let go before recording began, for example to allow the microphone.
        await recorder.cancel();
        _hintHold();
        return;
      }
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

  void _hintHold() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Hold the microphone to record, let go to send.'),
        ),
      );
  }

  void _holdMic(String requestId) {
    unawaited(HapticFeedback.mediumImpact());
    _holdingMic = true;
    _slideToCancel = false;
    unawaited(_startRecording(requestId));
  }

  void _slideMic(double dx) {
    final cancel = dx < -90;
    if (cancel != _slideToCancel) setState(() => _slideToCancel = cancel);
  }

  void _releaseMic(String requestId) {
    if (!_holdingMic) return;
    final cancel = _slideToCancel;
    final tooShort = _recordingLength < const Duration(milliseconds: 700);
    setState(() {
      _holdingMic = false;
      _slideToCancel = false;
    });
    // Not started yet: _startRecording sees that the button was let go.
    if (_recordingSince == null) return;
    if (tooShort && !cancel) _hintHold();
    unawaited(_finishRecording(requestId, send: !cancel && !tooShort));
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

  /// Replaces the text box while a voice message is recorded.
  Widget _buildRecordingBar(String requestId) => Row(
    children: [
      if (_holdingMic)
        const SizedBox(width: 12, height: 48)
      else
        // "Cancel" button; not shown while the microphone is held
        TextButton.icon(
          key: const ValueKey('cancelVoiceButton'),
          onPressed: () => _finishRecording(requestId, send: false),
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          icon: const Icon(Icons.delete_outline_rounded, size: 20),
          label: const Text('Cancel'),
        ),
      Icon(Icons.fiber_manual_record_rounded, color: AppColors.error, size: 16),
      const SizedBox(width: 6),
      // Recording time
      Text(
        formatLength(_recordingLength),
        semanticsLabel: 'Recording ${formatLength(_recordingLength)}',
        style: TextStyle(color: AppColors.textPrimary, fontSize: 15),
      ),
      if (_holdingMic)
        // Hint while holding the microphone
        Expanded(
          child: Text(
            _slideToCancel ? 'Let go to cancel' : '‹ Slide left to cancel',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _slideToCancel ? AppColors.error : AppColors.textSecondary,
              fontSize: 13,
            ),
          ),
        ),
    ],
  );

  /// Progress or error of the file being sent, above the text box.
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
          // Icon: sending or failed
          Icon(
            error == null ? Icons.upload_rounded : Icons.error_outline,
            color: error == null ? AppColors.primary : AppColors.error,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // What is being sent, or what went wrong
                Text(
                  error ?? 'Sending $name...',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: error == null
                        ? AppColors.textPrimary
                        : AppColors.error,
                    fontSize: 12.5,
                  ),
                ),
                if (error == null) ...[
                  const SizedBox(height: 6),
                  // Progress bar
                  LinearProgressIndicator(
                    value: _upload == null ? null : _progress,
                    color: AppColors.accent,
                    semanticsLabel: 'Sending $name',
                  ),
                ],
              ],
            ),
          ),
          if (error != null)
            // "Retry" button after a failure
            TextButton(
              key: const ValueKey('retryAttachmentButton'),
              onPressed: () => _sendOutgoing(requestId),
              child: const Text('Retry'),
            ),
          if (error != null)
            // "Discard" button after a failure
            TextButton(onPressed: _clearOutgoing, child: const Text('Discard'))
          else if (_upload != null)
            // "Cancel" button during the upload
            TextButton(
              key: const ValueKey('cancelUploadButton'),
              onPressed: () => _upload?.cancel(),
              child: const Text('Cancel'),
            ),
        ],
      ),
    );
  }

  void _handleDraftChanged(String _) => setState(() {});

  /// An icon with a text in the middle, for an empty chat or an error.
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
            Icon(icon, color: AppColors.textSecondary, size: 38),
            const SizedBox(height: 12),
            // Text
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              // "Retry" button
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

  /// Loads the chat first, then draws it.
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ChatData>(
      future: _chatFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          // The chat could not be opened
          return Scaffold(
            appBar: AppBar(title: const Text('Chat unavailable')),
            body: _stateMessage(
              icon: Icons.lock_outline,
              message: _openError(snapshot.error!),
              onRetry: _retryChat,
            ),
          );
        }
        if (!snapshot.hasData) {
          // Loading
          return Scaffold(
            appBar: AppBar(title: const Text('Chat')),
            body: Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            ),
          );
        }

        return PopScope(
          // Back closes the emoji list first.
          canPop: !_showEmoji,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => _showEmoji = false);
          },
          child: _buildChat(snapshot.data!),
        );
      },
    );
  }

  Future<void> _openSwapRating(_ChatData data, Student peer) async {
    try {
      final cached = AppActivity.instance.requestWith(data.otherUid);
      final SwapRequest request;
      if (cached != null &&
          cached.id == data.conversation.requestId &&
          cached.status == SwapRequestStatus.accepted) {
        request = cached;
      } else {
        request = await _service.getAcceptedSwapRequestForScheduling(
          data.conversation.requestId,
        );
      }
      if (!mounted) return;
      await Navigator.pushNamed(
        context,
        '/rating',
        arguments: RatingScreenArgs(swapRequest: request, peer: peer),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(friendlyError(error, action: 'open rating'))),
        );
    }
  }

  /// The page: top bar, messages, emoji list and text box.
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

        // The whole page
        return Scaffold(
          // Top bar with photo, name, call, schedule and menu
          appBar: AppBar(
            backgroundColor: AppColors.surface,
            elevation: 0,
            // Back arrow
            leading: IconButton(
              tooltip: 'Back',
              icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
            titleSpacing: 0,
            // Photo and name; tapping them opens the profile
            title: InkWell(
              onTap: student == null
                  ? null
                  : () => Navigator.pushNamed(
                      context,
                      '/student-detail',
                      arguments: student,
                    ),
              child: Row(
                children: [
                  const SizedBox(height: 48),
                  // Photo of the other student
                  UserAvatar(
                    name: partnerName,
                    image: student?.image,
                    radius: 19,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Name
                        Text(
                          partnerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                            height: 1.3,
                          ),
                        ),
                        if (_presence case final presence?)
                          // "online" or "last seen ..."
                          Text(
                            Presence.isOnline(presence)
                                ? 'online'
                                : lastSeenLabel(presence.lastSeen),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                              height: 1.3,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: student == null
                ? null
                : [
                    // Call button: choose voice or video
                    IconButton(
                      key: const ValueKey('chatCallButton'),
                      tooltip: 'Call $partnerName',
                      icon: Icon(
                        Icons.call_outlined,
                        color: AppColors.textPrimary,
                      ),
                      onPressed: () => _call(data, student),
                    ),
                    // Calendar button: plan a session
                    IconButton(
                      tooltip: 'Schedule session',
                      icon: Icon(
                        Icons.event_available_outlined,
                        color: AppColors.textPrimary,
                      ),
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/schedule',
                        arguments: data.conversation.requestId,
                      ),
                    ),
                    // Three-dot menu: Rate, Report and Block
                    PopupMenuButton<String>(
                      key: const ValueKey('chatMoreMenu'),
                      tooltip: 'More options',
                      color: AppColors.surface,
                      icon: Icon(Icons.more_vert, color: AppColors.textPrimary),
                      onSelected: (action) {
                        switch (action) {
                          case 'rate':
                            unawaited(_openSwapRating(data, student));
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
                      itemBuilder: (context) {
                        final existing = AppActivity.instance.myRatingForSwap(
                          data.conversation.requestId,
                        );
                        return [
                          // "Rate ..." or the rating already given
                          PopupMenuItem(
                            key: const ValueKey('chatRateMenuItem'),
                            value: 'rate',
                            child: ListTile(
                              leading: Icon(
                                existing == null
                                    ? Icons.star_outline_rounded
                                    : Icons.star_rounded,
                                color: AppColors.accent,
                              ),
                              title: Text(
                                existing == null
                                    ? 'Rate $partnerName'
                                    : 'Rated ${existing.rating}/5 · View rating',
                              ),
                            ),
                          ),
                          // "Report"
                          const PopupMenuItem(
                            value: 'report',
                            child: ListTile(
                              leading: Icon(Icons.flag_outlined),
                              title: Text('Report'),
                            ),
                          ),
                          // "Block"
                          const PopupMenuItem(
                            value: 'block',
                            child: ListTile(
                              leading: Icon(Icons.block_rounded),
                              title: Text('Block'),
                            ),
                          ),
                        ];
                      },
                    ),
                  ],
          ),
          // Messages on top, text box at the bottom
          body: Column(
            children: [
              Expanded(
                // Background drawings with the messages on top
                child: ChatBackground(
                  child: _buildMessageList(data, partnerName, student),
                ),
              ),
              _buildComposer(data.conversation.requestId, partnerName),
              if (_showEmoji) _buildEmoji(),
            ],
          ),
        );
      },
    );
  }

  void _call(_ChatData data, Student student) => showCallOptions(
    context,
    requestId: data.conversation.requestId,
    peerUid: data.otherUid,
    peerName: student.name,
    peerImage: student.image,
  );

  /// The list of messages, newest at the bottom.
  Widget _buildMessageList(
    _ChatData data,
    String partnerName,
    Student? student,
  ) {
    final error = _messagesError;
    if (error != null) {
      return _stateMessage(
        icon: Icons.error_outline,
        message: _messageError(error),
        onRetry: _retryChat,
      );
    }
    if (!_messagesLoaded) {
      return const Center(child: CircularProgressIndicator());
    }
    final messages = _sorted;
    if (messages.isEmpty) {
      return _stateMessage(
        icon: Icons.chat_bubble_outline,
        message: 'No messages yet. Send a message to start the conversation.',
      );
    }

    final readAt = _conversation?.readAt[data.otherUid];
    // The list, with the "go to latest" button on top
    return Stack(
      children: [
        ListView.builder(
          controller: _scrollController,
          // Starts at the newest message without having to scroll there.
          reverse: true,
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
          itemCount: messages.length + (_canLoadOlder ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == messages.length) {
              // Loading circle at the top while older messages load
              return const Padding(
                padding: EdgeInsets.all(12),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      semanticsLabel: 'Loading older messages',
                    ),
                  ),
                ),
              );
            }
            final message = messages[index];
            final previous = index + 1 < messages.length
                ? messages[index + 1]
                : null;
            final isMine = message.senderUid == data.currentUid;
            final newDay =
                previous == null ||
                !DateUtils.isSameDay(
                  previous.createdAt.toLocal(),
                  message.createdAt.toLocal(),
                );
            final status = _queue.contains(message)
                ? MessageStatus.sending
                : _delivery.statusOf(sentAt: message.createdAt, readAt: readAt);
            // One message bubble
            final bubble = MessageBubble(
              message: message,
              isMine: isMine,
              status: status,
              partnerName: partnerName,
              media: _media,
              startsGroup: newDay || previous.senderUid != message.senderUid,
              onCallBack: student == null ? null : () => _call(data, student),
            );
            final side = isMine ? 'sent' : 'received';
            return Column(
              key: ValueKey('chat-message-$side-${message.id}'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // "Today", "Yesterday" or the date
                if (newDay) DayChip(message.createdAt),
                if (message.call != null)
                  bubble
                else
                  // Slide to reply; hold for more options
                  SwipeToReply(
                    onReply: () => _startReply(message),
                    child: GestureDetector(
                      onLongPress: () => _showOptions(message, status),
                      child: bubble,
                    ),
                  ),
              ],
            );
          },
        ),
        if (_farFromLatest)
          // Round arrow button, shown after scrolling up
          Positioned(
            right: 12,
            bottom: 12,
            child: IconButton.filled(
              tooltip: 'Go to the latest message',
              style: IconButton.styleFrom(
                backgroundColor: AppColors.border,
                foregroundColor: AppColors.textPrimary,
              ),
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              onPressed: () => _scrollController.animateTo(
                0,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
              ),
            ),
          ),
      ],
    );
  }

  void _startReply(ConversationMessage message) {
    setState(
      () => _replyTo = (
        id: message.id,
        senderUid: message.senderUid,
        text: CloudFirestoreService.shortPreview(message.preview),
      ),
    );
    _inputFocus.requestFocus();
  }

  Future<void> _showOptions(
    ConversationMessage message,
    MessageStatus status,
  ) async {
    final attachment = message.attachment;
    final isMine = message.senderUid == _service.currentUserUid;
    unawaited(HapticFeedback.selectionClick());
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) {
        /// One row of the menu: icon and title.
        Widget option(String value, IconData icon, String title) => ListTile(
          leading: Icon(icon, color: AppColors.primary),
          title: Text(title),
          onTap: () => Navigator.pop(sheet, value),
        );
        // Menu shown when a message is held
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              option('reply', Icons.reply_rounded, 'Reply'),
              if (message.text.isNotEmpty)
                option('copy', Icons.copy_rounded, 'Copy text'),
              if (attachment != null)
                option('open', Icons.download_rounded, 'Open or save'),
              // When it was sent and whether it was delivered or read
              ListTile(
                leading: Icon(
                  Icons.info_outline_rounded,
                  color: AppColors.textSecondary,
                ),
                title: Text(
                  'Sent ${dayLabel(message.createdAt)} at '
                  '${clockTime(message.createdAt)}',
                ),
                subtitle: isMine
                    ? Text(switch (status) {
                        MessageStatus.read => 'Read',
                        MessageStatus.delivered => 'Delivered, not read yet',
                        _ => 'Not read yet',
                      })
                    : null,
              ),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    switch (action) {
      case 'reply':
        _startReply(message);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: message.text));
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Message copied.')));
      case 'open':
        await openAttachment(context, attachment!, _media);
    }
  }

  void _toggleEmoji() {
    if (_showEmoji) {
      _inputFocus.requestFocus();
    } else {
      _inputFocus.unfocus();
      setState(() => _showEmoji = true);
    }
  }

  /// The emoji list below the text box.
  Widget _buildEmoji() => SizedBox(
    height: 270,
    child: FutureBuilder<void>(
      future: _emojiLoaded ??= emoji.loadLibrary(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          // The list could not be downloaded
          return Center(
            child: TextButton(
              onPressed: () => setState(() => _emojiLoaded = null),
              child: const Text('Emoji not loaded. Retry'),
            ),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return emoji.EmojiPanel(
          controller: _textController,
          onChanged: () => _handleDraftChanged(_textController.text),
        );
      },
    ),
  );

  /// Everything at the bottom: errors, reply, text box and send button.
  Widget _buildComposer(String requestId, String partnerName) {
    final hasText = _textController.text.trim().isNotEmpty;
    // One attachment at a time.
    final canAttach = _outgoing == null;
    final recording = _recordingSince != null;
    final reply = _replyTo;
    // Background of the bottom area
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      color: AppColors.background,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_sendFailure != null)
              // Notice when a message was not sent
              Padding(
                padding: const EdgeInsets.only(left: 12, right: 4, bottom: 8),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: AppColors.error, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _sendFailure!,
                        style: TextStyle(
                          color: AppColors.error,
                          fontSize: 12.5,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    // "Retry" button
                    TextButton(
                      key: const ValueKey('chatRetrySendButton'),
                      onPressed: () => _sendQueue(requestId),
                      child: const Text('Retry'),
                    ),
                    // "Delete" button
                    TextButton(
                      onPressed: _discardUnsent,
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              ),
            if (_outgoing != null) _buildOutgoingStatus(requestId),
            if (reply != null && !recording)
              // The message being answered
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: QuotedMessage(
                        reply: reply,
                        name: reply.senderUid == _service.currentUserUid
                            ? 'You'
                            : partnerName,
                        color: AppColors.surface,
                      ),
                    ),
                    // "x" to stop answering
                    IconButton(
                      key: const ValueKey('cancelReplyButton'),
                      tooltip: 'Cancel reply',
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => setState(() => _replyTo = null),
                    ),
                  ],
                ),
              ),
            // Text box on the left, round button on the right
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  // Rounded box with the input, or the recording bar
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: recording
                        ? _buildRecordingBar(requestId)
                        : _buildInput(
                            requestId,
                            hasText: hasText,
                            canSend: hasText,
                            canAttach: canAttach,
                          ),
                  ),
                ),
                const SizedBox(width: 6),
                if (recording && !_holdingMic)
                  _roundButton(
                    key: const ValueKey('sendVoiceButton'),
                    tooltip: 'Send voice message',
                    icon: Icons.send_rounded,
                    onPressed: () => _finishRecording(requestId),
                  )
                else if (hasText)
                  _roundButton(
                    key: const ValueKey('chatSendButton'),
                    tooltip: 'Send message',
                    icon: Icons.send_rounded,
                    onPressed: () => _sendMessage(requestId),
                  )
                else
                  // Empty text box: microphone button
                  ChatMicButton(
                    key: const ValueKey('chatVoiceButton'),
                    enabled: canAttach,
                    holding: _holdingMic,
                    onTap: () => _startRecording(requestId),
                    onHold: () => _holdMic(requestId),
                    onSlide: _slideMic,
                    onRelease: () => _releaseMic(requestId),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The round teal button: Send.
  Widget _roundButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
  }) => IconButton(
    key: key,
    tooltip: tooltip,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      fixedSize: const Size(48, 48),
      backgroundColor: AppColors.primary,
      foregroundColor: AppColors.onPrimary,
      disabledBackgroundColor: AppColors.border,
    ),
    icon: Icon(icon, size: 21),
  );

  /// The text box with its emoji, attach and camera buttons.
  Widget _buildInput(
    String requestId, {
    required bool hasText,
    required bool canSend,
    required bool canAttach,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      // Emoji button
      IconButton(
        key: const ValueKey('chatEmojiButton'),
        tooltip: _showEmoji ? 'Keyboard' : 'Emoji',
        onPressed: _toggleEmoji,
        color: AppColors.textSecondary,
        icon: Icon(
          _showEmoji ? Icons.keyboard_outlined : Icons.emoji_emotions_outlined,
        ),
      ),
      Expanded(
        // Text box
        child: TextField(
          key: const ValueKey('chatMessageInput'),
          controller: _textController,
          focusNode: _inputFocus,
          minLines: 1,
          maxLines: 5,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.send,
          textCapitalization: TextCapitalization.sentences,
          maxLength: ConversationMessage.maxTextLength,
          buildCounter:
              (_, {required currentLength, required isFocused, maxLength}) =>
                  null,
          style: TextStyle(color: AppColors.textPrimary, fontSize: 15),
          decoration: const InputDecoration(
            hintText: 'Message',
            filled: false,
            isDense: true,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(vertical: 14),
          ),
          onChanged: _handleDraftChanged,
          // Keeps the keyboard open for the next message.
          onEditingComplete: () {},
          onSubmitted: (_) {
            if (canSend) unawaited(_sendMessage(requestId));
          },
        ),
      ),
      // Paper clip: photo, video or document
      IconButton(
        key: const ValueKey('chatAttachButton'),
        tooltip: 'Send a photo, video or document',
        onPressed: canAttach ? () => _attach(requestId) : null,
        color: AppColors.textSecondary,
        icon: const Icon(Icons.attach_file_rounded),
      ),
      if (hasCamera && !hasText)
        // Camera button, only on a phone and while nothing is typed
        IconButton(
          key: const ValueKey('chatCameraButton'),
          tooltip: 'Take a photo',
          onPressed: canAttach ? () => _attach(requestId, camera: true) : null,
          color: AppColors.textSecondary,
          icon: const Icon(Icons.photo_camera_outlined),
        ),
    ],
  );
}
