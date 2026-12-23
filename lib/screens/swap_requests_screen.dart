import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/conversation.dart';
import '../models/student.dart';
import '../models/swap_request.dart';
import '../services/app_activity.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/status_badge.dart';
import '../widgets/user_avatar.dart';
import 'rating_screen.dart';

/// My Requests, with an Incoming and an Outgoing tab.
class SwapRequestsScreen extends StatefulWidget {
  const SwapRequestsScreen({super.key, this.firestoreService});

  final CloudFirestoreService? firestoreService;

  /// How long a Decline can be undone before it is sent.
  static const undoWindow = Duration(seconds: 5);

  @override
  State<SwapRequestsScreen> createState() => _SwapRequestsScreenState();
}

class _SwapRequestsScreenState extends State<SwapRequestsScreen> {
  late final CloudFirestoreService _service =
      widget.firestoreService ?? CloudFirestoreService();
  final Map<String, Future<Student?>> _profileFutures = {};
  final Set<String> _processingRequestIds = {};
  final Set<String> _respondedRequestIds = {};
  final Set<String> _openingChatRequestIds = {};
  final Set<String> _openingScheduleRequestIds = {};

  /// Declines wait this long before being sent, so the user can Undo.
  static const undoWindow = SwapRequestsScreen.undoWindow;
  final Map<String, Timer> _pendingDeclines = {};

  @override
  void dispose() {
    // Leaving the screen commits any decline that was not undone.
    for (final entry in _pendingDeclines.entries.toList()) {
      entry.value.cancel();
      unawaited(
        _service.rejectSwapRequest(entry.key).catchError((Object error) {
          debugPrint('Could not send decline for ${entry.key}: $error');
        }),
      );
    }
    _pendingDeclines.clear();
    super.dispose();
  }

  void _scheduleDecline(SwapRequest request) {
    if (_pendingDeclines.containsKey(request.id) ||
        _processingRequestIds.contains(request.id) ||
        _respondedRequestIds.contains(request.id)) {
      return;
    }
    setState(() {
      _pendingDeclines[request.id] = Timer(undoWindow, () {
        _pendingDeclines.remove(request.id);
        if (mounted) unawaited(_respond(request, accept: false));
      });
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: undoWindow,
          content: const Text('Request declined.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _undoDecline(request.id),
          ),
        ),
      );
  }

  void _undoDecline(String requestId) {
    final timer = _pendingDeclines.remove(requestId);
    if (timer == null) return;
    timer.cancel();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Decline undone. The request is still pending.'),
        ),
      );
  }

  Future<Student?> _profileFor(String uid) =>
      _profileFutures.putIfAbsent(uid, () => _service.getPublicProfile(uid));

  void _retryProfile(String uid) {
    setState(() {
      _profileFutures.remove(uid);
    });
  }

  String _actionError(Object error) =>
      friendlyError(error, action: 'update the request');

  String _chatError(Object error) {
    if (error is FirebaseException) {
      return error.code == 'permission-denied' ||
              error.code == 'unauthenticated'
          ? 'Sign in as a participant to open this chat.'
          : 'Could not open this chat (${error.code}). Check your connection.';
    }
    if (error is StateError) {
      return 'Chat is available only to participants in an accepted request.';
    }
    return 'Could not open this chat. Please try again.';
  }

  void _navigateToChat(Conversation conversation) {
    unawaited(
      Navigator.pushNamed<void>(
        context,
        '/chat',
        arguments: conversation.requestId,
      ),
    );
  }

  Future<void> _respond(SwapRequest request, {required bool accept}) async {
    if (_processingRequestIds.contains(request.id) ||
        _respondedRequestIds.contains(request.id)) {
      return;
    }

    setState(() {
      _processingRequestIds.add(request.id);
    });
    Conversation? conversation;
    try {
      if (accept) {
        await _service.acceptSwapRequest(request.id);
        conversation = await _service.ensureConversationForAcceptedRequest(
          request.id,
        );
      } else {
        await _service.rejectSwapRequest(request.id);
      }
      if (!mounted) return;
      setState(() {
        _respondedRequestIds.add(request.id);
      });
      // A decline was already announced by the message that offered Undo.
      if (accept) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.surface,
            content: Text(
              'Swap request accepted.',
              style: TextStyle(color: AppColors.accent),
            ),
          ),
        );
      }
      if (conversation != null) _navigateToChat(conversation);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surface,
          content: Text(
            _actionError(error),
            style: TextStyle(color: AppColors.error),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _processingRequestIds.remove(request.id);
        });
      }
    }
  }

  Future<void> _withdraw(SwapRequest request) async {
    if (_processingRequestIds.contains(request.id)) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Cancel this request?',
      message:
          'It will disappear from the other student\'s list. You can send a '
          'new request later.',
      confirmLabel: 'Cancel request',
      cancelLabel: 'Keep request',
    );
    if (!confirmed || !mounted) return;
    setState(() => _processingRequestIds.add(request.id));
    String message = 'Request cancelled.';
    try {
      await _service.withdrawSwapRequest(request.id);
    } catch (error) {
      message = friendlyError(error, action: 'cancel the request');
    }
    if (!mounted) return;
    setState(() => _processingRequestIds.remove(request.id));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openChat(SwapRequest request) async {
    if (_processingRequestIds.contains(request.id)) return;

    setState(() {
      _processingRequestIds.add(request.id);
      _openingChatRequestIds.add(request.id);
    });
    Conversation? conversation;
    try {
      conversation = await _service.ensureConversationForAcceptedRequest(
        request.id,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.surface,
            content: Text(
              _chatError(error),
              style: TextStyle(color: AppColors.error),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _processingRequestIds.remove(request.id);
          _openingChatRequestIds.remove(request.id);
        });
      }
    }

    if (mounted && conversation != null) _navigateToChat(conversation);
  }

  Future<void> _openSchedule(SwapRequest request) async {
    if (_processingRequestIds.contains(request.id)) return;

    setState(() {
      _processingRequestIds.add(request.id);
      _openingScheduleRequestIds.add(request.id);
    });
    try {
      final acceptedRequest = await _service
          .getAcceptedSwapRequestForScheduling(request.id);
      if (mounted) {
        await Navigator.pushNamed<void>(
          context,
          '/schedule',
          arguments: acceptedRequest.id,
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.surface,
            content: Text(
              _actionError(error),
              style: TextStyle(color: AppColors.error),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _processingRequestIds.remove(request.id);
          _openingScheduleRequestIds.remove(request.id);
        });
      }
    }
  }

  Future<void> _openRating(SwapRequest request) async {
    final otherUid = request.senderUid == _service.currentUserUid
        ? request.receiverUid
        : request.senderUid;
    Student? peer;
    try {
      peer = await _profileFor(otherUid);
    } catch (_) {
      peer = null;
    }
    if (!mounted) return;
    await Navigator.pushNamed(
      context,
      '/rating',
      arguments: RatingScreenArgs(swapRequest: request, peer: peer),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Connects the two tabs with their pages
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        // Top bar with back arrow, title and tabs
        appBar: AppBar(
          elevation: 0,
          // Back arrow
          leading: IconButton(
            tooltip: 'Back',
            icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text('My Requests'),
          // The two tabs
          bottom: TabBar(
            indicatorColor: AppColors.accent,
            labelColor: AppColors.accent,
            unselectedLabelColor: AppColors.textSecondary,
            tabs: const [
              Tab(text: 'Incoming', icon: Icon(Icons.move_to_inbox_outlined)),
              Tab(text: 'Outgoing', icon: Icon(Icons.outbox_outlined)),
            ],
          ),
        ),
        // The page of each tab
        body: TabBarView(
          children: [
            // Requests from other students
            _SwapRequestListTab(
              key: const ValueKey('incomingRequestsTab'),
              service: _service,
              incoming: true,
              profileFor: _profileFor,
              onRetryProfile: _retryProfile,
              processingRequestIds: _processingRequestIds,
              respondedRequestIds: _respondedRequestIds,
              onRespond: _respond,
              onOpenChat: _openChat,
              openingChatRequestIds: _openingChatRequestIds,
              openingScheduleRequestIds: _openingScheduleRequestIds,
              onOpenSchedule: _openSchedule,
              onOpenRating: _openRating,
              pendingDeclineIds: _pendingDeclines.keys.toSet(),
              onDecline: _scheduleDecline,
              onUndoDecline: _undoDecline,
              onWithdraw: _withdraw,
            ),
            // Requests you sent
            _SwapRequestListTab(
              key: const ValueKey('outgoingRequestsTab'),
              service: _service,
              incoming: false,
              profileFor: _profileFor,
              onRetryProfile: _retryProfile,
              processingRequestIds: _processingRequestIds,
              respondedRequestIds: _respondedRequestIds,
              onRespond: _respond,
              onOpenChat: _openChat,
              openingChatRequestIds: _openingChatRequestIds,
              openingScheduleRequestIds: _openingScheduleRequestIds,
              onOpenSchedule: _openSchedule,
              onOpenRating: _openRating,
              pendingDeclineIds: _pendingDeclines.keys.toSet(),
              onDecline: _scheduleDecline,
              onUndoDecline: _undoDecline,
              onWithdraw: _withdraw,
            ),
          ],
        ),
      ),
    );
  }
}

/// The list in one tab. Incoming and Outgoing use the same widget.
class _SwapRequestListTab extends StatefulWidget {
  const _SwapRequestListTab({
    super.key,
    required this.service,
    required this.incoming,
    required this.profileFor,
    required this.onRetryProfile,
    required this.processingRequestIds,
    required this.respondedRequestIds,
    required this.onRespond,
    required this.onOpenChat,
    required this.openingChatRequestIds,
    required this.openingScheduleRequestIds,
    required this.onOpenSchedule,
    required this.onOpenRating,
    required this.pendingDeclineIds,
    required this.onDecline,
    required this.onWithdraw,
    required this.onUndoDecline,
  });

  final Set<String> pendingDeclineIds;
  final ValueChanged<SwapRequest> onDecline;
  final ValueChanged<String> onUndoDecline;
  final ValueChanged<SwapRequest> onWithdraw;
  final CloudFirestoreService service;
  final bool incoming;
  final Future<Student?> Function(String uid) profileFor;
  final ValueChanged<String> onRetryProfile;
  final Set<String> processingRequestIds;
  final Set<String> respondedRequestIds;
  final Future<void> Function(SwapRequest request, {required bool accept})
  onRespond;
  final Future<void> Function(SwapRequest request) onOpenChat;
  final Set<String> openingChatRequestIds;
  final Set<String> openingScheduleRequestIds;
  final Future<void> Function(SwapRequest request) onOpenSchedule;
  final Future<void> Function(SwapRequest request) onOpenRating;

  @override
  State<_SwapRequestListTab> createState() => _SwapRequestListTabState();
}

class _SwapRequestListTabState extends State<_SwapRequestListTab> {
  Stream<List<SwapRequest>>? _requests;
  String? _streamCreationError;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  void _subscribe() {
    try {
      _requests = widget.incoming
          ? widget.service.watchIncomingRequests()
          : widget.service.watchOutgoingRequests();
      _streamCreationError = null;
    } catch (error) {
      _requests = null;
      _streamCreationError = _loadError(error);
    }
  }

  String _loadError(Object error) {
    if (error is FirebaseException) {
      return 'Could not load requests (${error.code}). Check your connection and retry.';
    }
    return 'Could not load requests. Check your connection and retry.';
  }

  void _retry() {
    setState(_subscribe);
  }

  /// Icon with a message, for an empty list or an error, and a button.
  Widget _stateMessage({
    required IconData icon,
    required String message,
    VoidCallback? onRetry,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.textSecondary, size: 40),
            const SizedBox(height: 12),
            // Message
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14.5,
                height: 1.4,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              // Main button, for example "Find Matches"
              ElevatedButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: Text(actionLabel),
              ),
            ],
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

  @override
  Widget build(BuildContext context) {
    final stream = _requests;
    if (stream == null) {
      return _stateMessage(
        icon: Icons.error_outline,
        message: _streamCreationError ?? 'Could not load requests.',
        onRetry: _retry,
      );
    }

    return StreamBuilder<List<SwapRequest>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _stateMessage(
            icon: Icons.error_outline,
            message: _loadError(snapshot.error!),
            onRetry: _retry,
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          // Loading circle
          return Center(
            child: CircularProgressIndicator(color: AppColors.accent),
          );
        }

        final requests = snapshot.data ?? const <SwapRequest>[];
        if (requests.isEmpty) {
          return _stateMessage(
            icon: Icons.swap_horiz,
            message: 'No requests yet',
            actionLabel: 'Find Skill Matches',
            onAction: () => Navigator.pushNamed(context, '/match'),
          );
        }

        // The list of requests
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: requests.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final request = requests[index];
            final profileUid = widget.incoming
                ? request.senderUid
                : request.receiverUid;
            return _SwapRequestCard(
              request: request,
              incoming: widget.incoming,
              profileFuture: widget.profileFor(profileUid),
              onRetryProfile: () => widget.onRetryProfile(profileUid),
              isProcessing: widget.processingRequestIds.contains(request.id),
              hasResponded: widget.respondedRequestIds.contains(request.id),
              isOpeningChat: widget.openingChatRequestIds.contains(request.id),
              isOpeningSchedule: widget.openingScheduleRequestIds.contains(
                request.id,
              ),
              onAccept: () => widget.onRespond(request, accept: true),
              isDeclinePending: widget.pendingDeclineIds.contains(request.id),
              onReject: () => widget.onDecline(request),
              onUndoDecline: () => widget.onUndoDecline(request.id),
              onWithdraw: () => widget.onWithdraw(request),
              onOpenChat: () => widget.onOpenChat(request),
              onOpenSchedule: () => widget.onOpenSchedule(request),
              onOpenRating: () => widget.onOpenRating(request),
            );
          },
        );
      },
    );
  }
}

/// One request: student, skills, note, date and the buttons that fit.
class _SwapRequestCard extends StatelessWidget {
  const _SwapRequestCard({
    required this.request,
    required this.incoming,
    required this.profileFuture,
    required this.onRetryProfile,
    required this.isProcessing,
    required this.hasResponded,
    required this.isOpeningChat,
    required this.isOpeningSchedule,
    required this.onAccept,
    required this.onReject,
    required this.onOpenChat,
    required this.onOpenSchedule,
    required this.onOpenRating,
    required this.isDeclinePending,
    required this.onUndoDecline,
    required this.onWithdraw,
  });

  final bool isDeclinePending;
  final VoidCallback onUndoDecline;
  final VoidCallback onWithdraw;
  final SwapRequest request;
  final bool incoming;
  final Future<Student?> profileFuture;
  final VoidCallback onRetryProfile;
  final bool isProcessing;
  final bool hasResponded;
  final bool isOpeningChat;
  final bool isOpeningSchedule;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onOpenChat;
  final VoidCallback onOpenSchedule;
  final VoidCallback onOpenRating;

  String _dateLabel(DateTime value) {
    final date = value.toLocal();
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day/$month/${date.year}';
  }

  AppStatus get _status => switch (request.status) {
    SwapRequestStatus.pending => AppStatus.pending,
    SwapRequestStatus.accepted => AppStatus.accepted,
    SwapRequestStatus.rejected => AppStatus.declined,
  };

  /// Photo, name and department of the other student.
  Widget _buildProfile(BuildContext context) {
    return FutureBuilder<Student?>(
      future: profileFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          // The profile could not be loaded
          return Row(
            children: [
              Icon(Icons.person_off_outlined, color: AppColors.textSecondary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Could not load this student profile.',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              // "Retry" button
              TextButton(onPressed: onRetryProfile, child: const Text('Retry')),
            ],
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          // While loading
          return Row(
            children: [
              SizedBox(
                width: 42,
                height: 42,
                child: Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.accent,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Loading student profile...',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ],
          );
        }

        final student = snapshot.data;
        if (student == null) {
          // The account no longer exists
          return Row(
            children: [
              Icon(Icons.person_off_outlined, color: AppColors.textSecondary),
              const SizedBox(width: 10),
              Text(
                'Student profile unavailable.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ],
          );
        }

        // The profile
        return Row(
          children: [
            // Photo
            UserAvatar(name: student.name, image: student.image, radius: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Name
                  Text(
                    student.name,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // Department
                  Text(
                    student.department,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Pending, Accepted or Declined.
  Widget _buildStatus() => StatusBadge(_status);

  @override
  Widget build(BuildContext context) {
    // The card
    return Container(
      key: ValueKey('swapRequestCard-${request.id}'),
      padding: const EdgeInsets.all(16),
      decoration: AppColors.card(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Student on the left, status on the right
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildProfile(context)),
              const SizedBox(width: 8),
              _buildStatus(),
            ],
          ),
          const SizedBox(height: 16),
          // Plain language: say who teaches what instead of Offered/Requested.
          _skillLine(
            incoming ? 'They teach' : 'You teach',
            request.offeredSkill,
          ),
          const SizedBox(height: 8),
          _skillLine(
            incoming ? 'You teach' : 'They teach',
            request.requestedSkill,
          ),
          if (request.message != null &&
              request.message!.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            // Personal message
            Text(
              request.message!,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          ],
          const SizedBox(height: 14),
          // Date the request was sent
          Row(
            children: [
              Icon(
                Icons.calendar_today_outlined,
                color: AppColors.textSecondary,
                size: 14,
              ),
              const SizedBox(width: 6),
              Text(
                'Sent ${_dateLabel(request.createdAt)}',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
              ),
              const Spacer(),
            ],
          ),
          if (request.status == SwapRequestStatus.accepted) ...[
            const SizedBox(height: 10),
            // Accepted: Rate, Schedule and Open Chat
            Align(
              alignment: Alignment.centerRight,
              child: _buildAcceptedActions(),
            ),
          ] else if (incoming &&
              request.status == SwapRequestStatus.pending) ...[
            const SizedBox(height: 8),
            // Incoming and pending: Decline and Accept
            Align(alignment: Alignment.centerRight, child: _buildActions()),
          ] else if (!incoming &&
              request.status == SwapRequestStatus.pending) ...[
            const SizedBox(height: 8),
            // Outgoing and pending: what happens next
            Text(
              'Request sent — waiting for a reply. Chat and scheduling unlock once it is accepted.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
            ),
            Align(
              alignment: Alignment.centerRight,
              // "Cancel request" button
              child: TextButton.icon(
                key: ValueKey('withdrawRequest-${request.id}'),
                onPressed: isProcessing ? null : onWithdraw,
                icon: const Icon(Icons.close_rounded, size: 18),
                label: Text(isProcessing ? 'Cancelling...' : 'Cancel request'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// One line such as "You learn: Python".
  Widget _skillLine(String label, String skill) => Row(
    children: [
      SizedBox(
        width: 84,
        child: Text(
          '$label:',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
      ),
      Expanded(
        child: Text(
          skill,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );

  /// Accept and Decline, or the state after tapping one of them.
  Widget _buildActions() {
    if (isProcessing) {
      // While the answer is being saved
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            'Updating...',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      );
    }
    if (hasResponded) {
      return Text(
        'Response saved',
        style: TextStyle(color: AppColors.accent, fontSize: 12),
      );
    }
    if (isDeclinePending) {
      // Just declined: Undo for a few seconds
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cancel_outlined, color: AppColors.error, size: 16),
          const SizedBox(width: 6),
          Text(
            'Declining...',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(width: 6),
          // "Undo" button
          TextButton.icon(
            key: ValueKey('undoDecline-${request.id}'),
            onPressed: onUndoDecline,
            icon: const Icon(Icons.undo_rounded, size: 18),
            label: const Text('Undo'),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 6,
      children: [
        // "Decline" button
        TextButton(
          key: ValueKey('rejectRequest-${request.id}'),
          onPressed: onReject,
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          child: const Text('Decline'),
        ),
        // "Accept" button
        ElevatedButton(
          key: ValueKey('acceptRequest-${request.id}'),
          onPressed: onAccept,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          child: const Text('Accept'),
        ),
      ],
    );
  }

  /// Rate, Schedule and Open Chat, for an accepted request.
  Widget _buildAcceptedActions() => ListenableBuilder(
    listenable: AppActivity.instance,
    builder: (context, _) {
      final existingRating = AppActivity.instance.myRatingForSwap(request.id);
      return Wrap(
        spacing: 6,
        runSpacing: 6,
        alignment: WrapAlignment.end,
        children: [
          // "Rate" button, or the stars already given
          OutlinedButton.icon(
            key: ValueKey('rateRequest-${request.id}'),
            onPressed: onOpenRating,
            icon: Icon(
              existingRating == null
                  ? Icons.star_outline_rounded
                  : Icons.star_rounded,
              color: AppColors.accent,
              size: 16,
            ),
            label: Text(
              existingRating == null
                  ? 'Rate'
                  : 'Rated ${existingRating.rating}/5',
            ),
          ),
          // "Schedule" button
          OutlinedButton.icon(
            key: ValueKey('scheduleRequest-${request.id}'),
            onPressed: isOpeningSchedule ? null : onOpenSchedule,
            icon: isOpeningSchedule
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.accent,
                    ),
                  )
                : const Icon(Icons.event_available_outlined, size: 16),
            label: Text(isOpeningSchedule ? 'Opening...' : 'Schedule'),
          ),
          // "Open Chat" button
          ElevatedButton.icon(
            key: ValueKey('openChat-${request.id}'),
            onPressed: isOpeningChat ? null : onOpenChat,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
            ),
            icon: isOpeningChat
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.textPrimary,
                    ),
                  )
                : const Icon(Icons.chat_bubble_outline, size: 16),
            label: Text(isOpeningChat ? 'Opening...' : 'Open Chat'),
          ),
        ],
      );
    },
  );
}
