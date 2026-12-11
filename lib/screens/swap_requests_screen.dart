import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/conversation.dart';
import '../models/student.dart';
import '../models/swap_request.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../widgets/user_avatar.dart';

class SwapRequestsScreen extends StatefulWidget {
  const SwapRequestsScreen({super.key, this.firestoreService});

  final CloudFirestoreService? firestoreService;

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

  Future<Student?> _profileFor(String uid) =>
      _profileFutures.putIfAbsent(uid, () => _service.getPublicProfile(uid));

  void _retryProfile(String uid) {
    setState(() {
      _profileFutures.remove(uid);
    });
  }

  String _actionError(Object error) {
    if (error is FirebaseException) {
      return error.message?.trim().isNotEmpty == true
          ? error.message!
          : 'Could not update the request (${error.code}).';
    }
    return 'Could not update the request: $error';
  }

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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.cardBg,
          content: Text(
            accept ? 'Swap request accepted.' : 'Swap request rejected.',
            style: const TextStyle(color: AppColors.accentCyan),
          ),
        ),
      );
      if (conversation != null) _navigateToChat(conversation);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.cardBg,
          content: Text(
            _actionError(error),
            style: const TextStyle(color: AppColors.accentPink),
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
            backgroundColor: AppColors.cardBg,
            content: Text(
              _chatError(error),
              style: const TextStyle(color: AppColors.accentPink),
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
            backgroundColor: AppColors.cardBg,
            content: Text(
              _actionError(error),
              style: const TextStyle(color: AppColors.accentPink),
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

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text(
            'My Requests',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          bottom: const TabBar(
            indicatorColor: AppColors.accentCyan,
            labelColor: AppColors.accentCyan,
            unselectedLabelColor: AppColors.textMuted,
            tabs: [
              Tab(text: 'Incoming'),
              Tab(text: 'Outgoing'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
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
            ),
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
            ),
          ],
        ),
      ),
    );
  }
}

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
  });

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
            Icon(icon, color: AppColors.textMuted, size: 40),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14.5,
                height: 1.4,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: Text(actionLabel),
              ),
            ],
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
          return const Center(
            child: CircularProgressIndicator(color: AppColors.accentCyan),
          );
        }

        final requests = snapshot.data ?? const <SwapRequest>[];
        if (requests.isEmpty) {
          return _stateMessage(
            icon: Icons.swap_horiz,
            message: widget.incoming
                ? 'You have no incoming requests yet.'
                : 'You have not sent any requests yet.',
            actionLabel: 'Find Skill Matches',
            onAction: () => Navigator.pushNamed(context, '/match'),
          );
        }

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
              onReject: () => widget.onRespond(request, accept: false),
              onOpenChat: () => widget.onOpenChat(request),
              onOpenSchedule: () => widget.onOpenSchedule(request),
            );
          },
        );
      },
    );
  }
}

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
  });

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

  String _dateLabel(DateTime value) {
    final date = value.toLocal();
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day/$month/${date.year}';
  }

  Color get _statusColor => switch (request.status) {
    SwapRequestStatus.pending => AppColors.accentGold,
    SwapRequestStatus.accepted => AppColors.accentCyan,
    SwapRequestStatus.rejected => AppColors.accentPink,
  };

  Widget _buildProfile(BuildContext context) {
    return FutureBuilder<Student?>(
      future: profileFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Row(
            children: [
              const Icon(Icons.person_off_outlined, color: AppColors.textMuted),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Could not load this student profile.',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              TextButton(onPressed: onRetryProfile, child: const Text('Retry')),
            ],
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Row(
            children: [
              SizedBox(
                width: 42,
                height: 42,
                child: Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.accentCyan,
                  ),
                ),
              ),
              SizedBox(width: 12),
              Text(
                'Loading student profile...',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ],
          );
        }

        final student = snapshot.data;
        if (student == null) {
          return const Row(
            children: [
              Icon(Icons.person_off_outlined, color: AppColors.textMuted),
              SizedBox(width: 10),
              Text(
                'Student profile unavailable.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ],
          );
        }

        return Row(
          children: [
            UserAvatar(
              name: student.name,
              image: student.image,
              radius: 24,
              showGlow: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    student.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    student.department,
                    style: const TextStyle(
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

  Widget _buildStatus() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: _statusColor.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: _statusColor.withValues(alpha: 0.5)),
    ),
    child: Text(
      request.status.name[0].toUpperCase() + request.status.name.substring(1),
      style: TextStyle(
        color: _statusColor,
        fontSize: 11,
        fontWeight: FontWeight.bold,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey('swapRequestCard-${request.id}'),
      padding: const EdgeInsets.all(16),
      decoration: AppColors.glassBoxDecoration(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildProfile(context)),
              const SizedBox(width: 8),
              _buildStatus(),
            ],
          ),
          const SizedBox(height: 16),
          _skillLine('Offered', request.offeredSkill, AppColors.accentCyan),
          const SizedBox(height: 8),
          _skillLine('Requested', request.requestedSkill, AppColors.accentPink),
          if (request.message != null &&
              request.message!.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              request.message!,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                color: AppColors.textMuted,
                size: 14,
              ),
              const SizedBox(width: 6),
              Text(
                _dateLabel(request.createdAt),
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
              const Spacer(),
            ],
          ),
          if (request.status == SwapRequestStatus.accepted) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: _buildAcceptedActions(),
            ),
          ] else if (incoming &&
              request.status == SwapRequestStatus.pending) ...[
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerRight, child: _buildActions()),
          ],
        ],
      ),
    );
  }

  Widget _skillLine(String label, String skill, Color color) => Row(
    children: [
      SizedBox(
        width: 78,
        child: Text(
          '$label:',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
      ),
      Expanded(
        child: Text(
          skill,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );

  Widget _buildActions() {
    if (isProcessing) {
      return const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.accentCyan,
            ),
          ),
          SizedBox(width: 8),
          Text(
            'Updating...',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      );
    }
    if (hasResponded) {
      return const Text(
        'Response saved',
        style: TextStyle(color: AppColors.accentCyan, fontSize: 12),
      );
    }

    return Wrap(
      spacing: 6,
      children: [
        TextButton(
          key: ValueKey('rejectRequest-${request.id}'),
          onPressed: onReject,
          style: TextButton.styleFrom(foregroundColor: AppColors.accentPink),
          child: const Text('Reject'),
        ),
        ElevatedButton(
          key: ValueKey('acceptRequest-${request.id}'),
          onPressed: onAccept,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          child: const Text('Accept'),
        ),
      ],
    );
  }

  Widget _buildAcceptedActions() => Wrap(
    spacing: 6,
    children: [
      OutlinedButton.icon(
        key: ValueKey('scheduleRequest-${request.id}'),
        onPressed: isOpeningSchedule ? null : onOpenSchedule,
        icon: isOpeningSchedule
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.accentCyan,
                ),
              )
            : const Icon(Icons.event_available_outlined, size: 16),
        label: Text(isOpeningSchedule ? 'Opening...' : 'Schedule'),
      ),
      ElevatedButton.icon(
        key: ValueKey('openChat-${request.id}'),
        onPressed: isOpeningChat ? null : onOpenChat,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
        ),
        icon: isOpeningChat
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.chat_bubble_outline, size: 16),
        label: Text(isOpeningChat ? 'Opening...' : 'Open Chat'),
      ),
    ],
  );
}
