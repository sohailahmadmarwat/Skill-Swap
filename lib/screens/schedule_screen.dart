import 'dart:async';

import 'package:flutter/material.dart';

import '../models/scheduled_session.dart';
import '../models/session_rating.dart';
import '../models/student.dart';
import '../models/swap_request.dart';
import '../models/user_session.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';
import '../utils/local_time_resolution.dart';
import '../widgets/confirm_dialog.dart';
import 'call_screen.dart';
import '../widgets/status_badge.dart';
import '../widgets/user_avatar.dart';
import 'rating_screen.dart';

/// My Sessions, or the sessions of one swap when [requestId] is given.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key, this.requestId, this.firestoreService});

  final String? requestId;
  final CloudFirestoreService? firestoreService;

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  late final CloudFirestoreService _service =
      widget.firestoreService ?? CloudFirestoreService();
  final Map<String, Future<Student?>> _profileFutures = {};
  final Map<String, SessionRating> _myRatingsBySessionId = {};
  StreamSubscription<List<SessionRating>>? _ratingsSubscription;
  Stream<List<ScheduledSession>>? _sessionsStream;
  Future<SwapRequest>? _requestFuture;
  Object? _streamCreationError;

  /// Latest snapshot of all my sessions, used to prevent double booking.
  List<ScheduledSession> _latestSessions = const [];

  @override
  void initState() {
    super.initState();
    _watchSessions();
    _watchMyRatings();
    final requestId = widget.requestId;
    if (requestId != null) {
      _requestFuture = _service.getAcceptedSwapRequestForScheduling(requestId);
    }
  }

  @override
  void dispose() {
    unawaited(_ratingsSubscription?.cancel());
    super.dispose();
  }

  void _watchMyRatings() {
    unawaited(_ratingsSubscription?.cancel());
    try {
      _ratingsSubscription = _service.watchMySubmittedRatings().listen((
        ratings,
      ) {
        if (!mounted) return;
        setState(() {
          _myRatingsBySessionId
            ..clear()
            ..addEntries(ratings.map((item) => MapEntry(item.sessionId, item)));
        });
      }, onError: (_) {});
    } catch (_) {
      // Optional rating stream may not be available in isolated unit mocks.
    }
  }

  void _watchSessions() {
    try {
      _sessionsStream = _service.watchScheduledSessions();
      _streamCreationError = null;
    } catch (error) {
      _sessionsStream = null;
      _streamCreationError = error;
    }
  }

  void _retry() {
    setState(() {
      _watchSessions();
      if (widget.requestId != null) {
        _requestFuture = _service.getAcceptedSwapRequestForScheduling(
          widget.requestId!,
        );
      }
    });
  }

  Future<Student?> _profileFor(String uid) =>
      _profileFutures.putIfAbsent(uid, () => _service.getPublicProfile(uid));

  Future<void> _openProposalForm({
    required String requestId,
    String? rescheduledFromSessionId,
    ScheduledSession? rebookFrom,
  }) async {
    try {
      final request = await _service.getAcceptedSwapRequestForScheduling(
        requestId,
      );
      if (!mounted) return;
      final submitted = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        builder: (context) => _SessionProposalSheet(
          service: _service,
          request: request,
          rescheduledFromSessionId: rescheduledFromSessionId,
          existingSessions: _latestSessions,
          initialStart: rebookFrom == null
              ? null
              : _nextSameSlot(rebookFrom.startsAt),
          initialDurationMinutes: rebookFrom?.durationMinutes,
        ),
      );
      if (submitted == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Session proposal sent.'),
            duration: Duration(seconds: 4),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_actionError(error))));
    }
  }

  String _actionError(Object error) =>
      friendlyError(error, action: 'open scheduling for this swap');

  /// Quick rebooking: same weekday and time, the next time it is in the future.
  static DateTime _nextSameSlot(DateTime previousStartUtc) {
    final previous = previousStartUtc.toLocal();
    final now = DateTime.now();
    var candidate = DateTime(
      now.year,
      now.month,
      now.day,
      previous.hour,
      previous.minute,
    );
    while (candidate.weekday != previous.weekday || !candidate.isAfter(now)) {
      candidate = DateTime(
        candidate.year,
        candidate.month,
        candidate.day + 1,
        previous.hour,
        previous.minute,
      );
    }
    return candidate;
  }

  Future<void> _openRating(ScheduledSession session, Student? peer) async {
    await Navigator.pushNamed(
      context,
      '/rating',
      arguments: RatingScreenArgs(session: session, peer: peer),
    );
  }

  Future<void> _showSessionDetails(ScheduledSession session) async {
    final uid = _service.currentUserUid;
    if (uid == null || !session.participantUids.contains(uid)) return;
    final otherUid = session.participantUids.firstWhere(
      (value) => value != uid,
    );
    final otherProfileFuture = _profileFor(otherUid);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (context) => _SessionDetailsSheet(
        session: session,
        currentUid: uid,
        otherProfile: otherProfileFuture,
        existingRating: _myRatingsBySessionId[session.id],
        onAction: (action) => _changeSessionStatus(session, action),
        onReschedule: () {
          Navigator.pop(context);
          _openProposalForm(
            requestId: session.requestId,
            rescheduledFromSessionId: session.id,
          );
        },
        onRate: (peer) {
          Navigator.pop(context);
          _openRating(session, peer);
        },
        onBookAgain: () {
          Navigator.pop(context);
          _openProposalForm(requestId: session.requestId, rebookFrom: session);
        },
      ),
    );
  }

  /// An already accepted session that overlaps [session], if any. The session
  /// being replaced by a reschedule does not count.
  ScheduledSession? _acceptedClashFor(ScheduledSession session) {
    for (final other in _latestSessions) {
      if (other.status != ScheduledSessionStatus.accepted ||
          other.id == session.id ||
          other.id == session.rescheduledFromSessionId) {
        continue;
      }
      if (other.startsAt.isBefore(session.endsAt) &&
          other.endsAt.isAfter(session.startsAt)) {
        return other;
      }
    }
    return null;
  }

  Future<void> _changeSessionStatus(
    ScheduledSession session,
    _SessionAction action,
  ) async {
    switch (action) {
      case _SessionAction.accept:
        final clash = _acceptedClashFor(session);
        if (clash != null) {
          throw _DoubleBookingException(
            'Double booking: this overlaps your accepted session on '
            '${_dateLabelLong(clash.startsAt)} at '
            '${_timeLabel(clash.startsAt)}. Reschedule one of them first.',
          );
        }
        await _service.acceptScheduledSession(session.id);
      case _SessionAction.decline:
        await _service.declineScheduledSession(session.id);
      case _SessionAction.cancel:
        await _service.cancelScheduledSession(session.id);
    }
  }

  /// Icon with a message, for an empty list or an error, and a button.
  Widget _state({
    required IconData icon,
    required String message,
    VoidCallback? onRetry,
    String? actionLabel,
    VoidCallback? onAction,
  }) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: AppColors.textSecondary, size: 42),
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
            // Main button, for example "View My Requests"
            ElevatedButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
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

  @override
  Widget build(BuildContext context) {
    final requestId = widget.requestId;
    // The whole page
    return Scaffold(
      // Top bar
      appBar: AppBar(
        // Back arrow
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(requestId == null ? 'My Sessions' : 'Schedule Sessions'),
      ),
      // The main action sits at the bottom, within thumb reach.
      bottomNavigationBar: requestId == null
          ? null
          : FutureBuilder<SwapRequest>(
              future: _requestFuture,
              builder: (context, snapshot) {
                final request = snapshot.data;
                if (request == null) return const SizedBox.shrink();
                return SafeArea(
                  minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  // "Propose a session" button
                  child: ElevatedButton.icon(
                    key: const ValueKey('proposeSessionButton'),
                    onPressed: () => _openProposalForm(requestId: request.id),
                    icon: const Icon(Icons.add_alarm_outlined),
                    label: const Text('Propose a session'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.onPrimary,
                      minimumSize: const Size.fromHeight(52),
                    ),
                  ),
                );
              },
            ),
      body: _streamCreationError != null
          ? _state(
              icon: Icons.error_outline,
              message: 'Could not load sessions. Check your connection.',
              onRetry: _retry,
            )
          : requestId == null
          ? _buildSessionList()
          // Loads the swap first, to make sure it was accepted
          : FutureBuilder<SwapRequest>(
              future: _requestFuture,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _state(
                    icon: Icons.lock_outline,
                    message:
                        'Scheduling is available only to participants in an accepted swap request.',
                    onRetry: _retry,
                  );
                }
                if (!snapshot.hasData) {
                  return Center(
                    child: CircularProgressIndicator(color: AppColors.accent),
                  );
                }
                return _buildSessionList(request: snapshot.data);
              },
            ),
    );
  }

  /// The live list of sessions.
  Widget _buildSessionList({SwapRequest? request}) {
    final stream = _sessionsStream;
    if (stream == null) {
      return _state(
        icon: Icons.error_outline,
        message: 'Could not start the session stream.',
        onRetry: _retry,
      );
    }

    return StreamBuilder<List<ScheduledSession>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _state(
            icon: Icons.error_outline,
            message: 'Could not load sessions. Check your connection.',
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

        _latestSessions = snapshot.data ?? const <ScheduledSession>[];
        final sessions = _latestSessions
            .where(
              (session) => request == null || session.requestId == request.id,
            )
            .toList(growable: false);
        if (request == null && sessions.isEmpty) {
          return _state(
            icon: Icons.event_available_outlined,
            message:
                'No sessions yet. Open an accepted request to propose a learning session.',
            actionLabel: 'Open My Requests',
            onAction: () => Navigator.pushNamed(context, '/swap-requests'),
          );
        }

        // The list
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            if (request != null) ...[
              _requestHeader(request),
              const SizedBox(height: 14),
            ],
            if (sessions.isEmpty)
              _state(
                icon: Icons.event_available_outlined,
                message: 'No sessions have been proposed for this swap yet.',
              )
            else
              ..._sessionSections(sessions),
          ],
        );
      },
    );
  }

  List<Widget> _sessionSections(List<ScheduledSession> sessions) {
    final now = DateTime.now().toUtc();
    final upcoming = sessions
        .where(
          (session) =>
              session.startsAt.isAfter(now) &&
              (session.status == ScheduledSessionStatus.pending ||
                  session.status == ScheduledSessionStatus.accepted),
        )
        .toList();
    final upcomingIds = upcoming.map((session) => session.id).toSet();
    final history =
        sessions.where((session) => !upcomingIds.contains(session.id)).toList()
          ..sort((first, second) => second.startsAt.compareTo(first.startsAt));

    return [
      // Group: upcoming sessions
      if (upcoming.isNotEmpty) ...[
        _sectionTitle('Upcoming'),
        for (final session in upcoming)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _sessionCard(session),
          ),
      ],
      // Group: past and cancelled sessions
      if (history.isNotEmpty) ...[
        _sectionTitle('Session history'),
        for (final session in history)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _sessionCard(session),
          ),
      ],
    ];
  }

  /// Heading of a group.
  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
    child: Text(
      title,
      style: TextStyle(
        color: AppColors.textSecondary,
        fontSize: 13,
        fontWeight: FontWeight.bold,
      ),
    ),
  );

  /// Card at the top with the two skills of this swap.
  Widget _requestHeader(SwapRequest request) => Container(
    padding: const EdgeInsets.all(16),
    decoration: AppColors.card(radius: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Heading of the card
        Text(
          'Accepted skill swap',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        // The two skills
        Text(
          '${request.offeredSkill}  ↔  ${request.requestedSkill}',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        // Hint
        Text(
          'Tap "Propose a session" below to suggest a day and time.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
        ),
      ],
    ),
  );

  /// One session in the list. Tapping it opens the details.
  Widget _sessionCard(ScheduledSession session) {
    final uid = _service.currentUserUid;
    final otherUid = uid == null
        ? null
        : session.participantUids.firstWhere(
            (participantUid) => participantUid != uid,
          );
    final profileFuture = otherUid == null ? null : _profileFor(otherUid);

    return FutureBuilder<Student?>(
      future: profileFuture,
      builder: (context, snapshot) {
        final name = snapshot.data?.name ?? 'Swap participant';
        final localStart = session.startsAt.toLocal();
        // Makes the card tappable
        return InkWell(
          key: ValueKey('session-${session.id}'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => _showSessionDetails(session),
          // The card
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: AppColors.card(radius: 18),
            child: Row(
              children: [
                // Photo of the partner
                UserAvatar(name: name, image: snapshot.data?.image, radius: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Name of the partner
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 5),
                      // Date and time
                      Text(
                        '${_dateLabel(localStart)} · ${_timeLabel(localStart)}',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      // Length and time zone
                      Text(
                        '${session.durationMinutes} min · ${_timeZoneLabel(localStart)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Right side: status and rating button
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _statusChip(session),
                    if (_myRatingsBySessionId[session.id] != null) ...[
                      const SizedBox(height: 6),
                      // Rating already given; opens it
                      TextButton.icon(
                        key: ValueKey('rateSessionCard-${session.id}'),
                        onPressed: () => _openRating(session, snapshot.data),
                        icon: Icon(
                          Icons.star_rounded,
                          color: AppColors.accent,
                          size: 16,
                        ),
                        label: Text(
                          'Rated ${_myRatingsBySessionId[session.id]!.rating}/5',
                        ),
                      ),
                    ] else if (session.isCompletedAt(
                      DateTime.now().toUtc(),
                    )) ...[
                      const SizedBox(height: 6),
                      // "Rate" button
                      OutlinedButton.icon(
                        key: ValueKey('rateSessionCard-${session.id}'),
                        onPressed: () => _openRating(session, snapshot.data),
                        icon: Icon(
                          Icons.star_outline_rounded,
                          color: AppColors.accent,
                          size: 16,
                        ),
                        label: const Text('Rate'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Pending, Accepted, Declined, Cancelled or Completed.
  Widget _statusChip(ScheduledSession session) =>
      StatusBadge(_appStatusFor(session));
}

/// What a student can do with a session.
enum _SessionAction { accept, decline, cancel }

/// Bottom sheet with everything about one session.
class _SessionDetailsSheet extends StatefulWidget {
  const _SessionDetailsSheet({
    required this.session,
    required this.currentUid,
    required this.otherProfile,
    required this.existingRating,
    required this.onAction,
    required this.onReschedule,
    required this.onRate,
    required this.onBookAgain,
  });

  final VoidCallback onBookAgain;
  final ScheduledSession session;
  final String currentUid;
  final Future<void> Function(_SessionAction action) onAction;
  final Future<Student?> otherProfile;
  final SessionRating? existingRating;
  final VoidCallback onReschedule;
  final ValueChanged<Student?> onRate;

  @override
  State<_SessionDetailsSheet> createState() => _SessionDetailsSheetState();
}

class _SessionDetailsSheetState extends State<_SessionDetailsSheet> {
  bool _processing = false;
  String? _error;

  Future<void> _runAction(_SessionAction action) async {
    if (_processing) return;
    // Error prevention: cancelling or declining needs an explicit confirm.
    if (action != _SessionAction.accept) {
      final isCancel = action == _SessionAction.cancel;
      final confirmed = await showConfirmDialog(
        context,
        title: isCancel ? 'Cancel this session?' : 'Decline this proposal?',
        message: isCancel
            ? 'Your partner will see it as Cancelled. To keep learning, you can '
                  'choose Reschedule instead.'
            : 'The proposed time will be marked Declined. You can propose a '
                  'different time afterwards.',
        confirmLabel: isCancel ? 'Cancel session' : 'Decline',
        cancelLabel: isCancel ? 'Keep session' : 'Go back',
      );
      if (!confirmed || !mounted) return;
    }
    setState(() {
      _processing = true;
      _error = null;
    });
    try {
      await widget.onAction(action);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _processing = false;
          _error = error is _DoubleBookingException
              ? error.message
              : friendlyError(error, action: 'update this session');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final localStart = session.startsAt.toLocal();
    return SafeArea(
      // Space around the sheet
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        // Loads the name of the partner
        child: FutureBuilder<Student?>(
          future: widget.otherProfile,
          builder: (context, snapshot) {
            final otherName = snapshot.data?.name ?? 'Swap participant';
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title, status and close button
                Row(
                  children: [
                    Expanded(
                      // Title
                      child: Text(
                        'Session details',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    // Status label
                    StatusBadge(_appStatusFor(session)),
                    // Close button
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _detailLine('Date', _dateLabel(localStart)),
                _detailLine(
                  'Start time',
                  '${_timeLabel(localStart)} · ${_timeZoneLabel(localStart)}',
                ),
                _detailLine('Duration', '${session.durationMinutes} minutes'),
                _detailLine(
                  'Participants',
                  '${UserSession.currentUser.name} and $otherName',
                ),
                if (session.notes?.isNotEmpty == true)
                  _detailLine('Notes', session.notes!),
                if (widget.existingRating != null)
                  _detailLine(
                    'Your rating',
                    '${widget.existingRating!.rating}/5 stars',
                  ),
                const SizedBox(height: 12),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    // What went wrong
                    child: Text(
                      _error!,
                      style: TextStyle(color: AppColors.error),
                    ),
                  ),
                _actions(session, snapshot.data),
              ],
            );
          },
        ),
      ),
    );
  }

  /// One line with a label on the left and its value on the right.
  Widget _detailLine(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 100,
          // Label
          child: Text(
            label,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ),
        Expanded(
          // Value
          child: Text(
            value,
            style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
          ),
        ),
      ],
    ),
  );

  /// The buttons that fit this session right now.
  Widget _actions(ScheduledSession session, Student? peer) {
    final isParticipant = session.participantUids.contains(widget.currentUid);
    final expired = session.isExpiredAt(DateTime.now());
    final canAccept =
        session.isOpenProposalAt(DateTime.now()) &&
        widget.currentUid != session.proposedByUid &&
        isParticipant;
    final canDecline =
        session.isOpenProposalAt(DateTime.now()) && isParticipant;
    final canManageAccepted =
        session.status == ScheduledSessionStatus.accepted &&
        isParticipant &&
        session.startsAt.isAfter(DateTime.now().toUtc());
    final canRate =
        isParticipant && session.isCompletedAt(DateTime.now().toUtc());
    // Quick rebooking for any session that is finished or no longer active.
    final canBookAgain =
        isParticipant &&
        (canRate ||
            expired ||
            session.status == ScheduledSessionStatus.cancelled ||
            session.status == ScheduledSessionStatus.declined);

    // The call opens 10 minutes early and stays available until the end.
    final now = DateTime.now().toUtc();
    final canJoin =
        isParticipant &&
        session.status == ScheduledSessionStatus.accepted &&
        now.isAfter(session.startsAt.subtract(const Duration(minutes: 10))) &&
        now.isBefore(session.endsAt);

    if (!canAccept &&
        !canJoin &&
        !canDecline &&
        !canManageAccepted &&
        !canRate &&
        !canBookAgain) {
      return const SizedBox.shrink();
    }

    if (_processing) {
      return Center(child: CircularProgressIndicator(color: AppColors.accent));
    }

    // The buttons wrap to the next line when needed
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 8,
      children: [
        if (canJoin)
          // "Start session call" button, from 10 minutes before the start
          ElevatedButton.icon(
            key: const ValueKey('joinSessionCallButton'),
            onPressed: () => showCallOptions(
              context,
              requestId: session.requestId,
              peerUid: session.participantUids.firstWhere(
                (uid) => uid != widget.currentUid,
              ),
              peerName: peer?.name ?? 'your partner',
              peerImage: peer?.image,
            ),
            icon: const Icon(Icons.videocam_outlined, size: 18),
            label: const Text('Start session call'),
          ),
        if (canBookAgain)
          // "Book again" button, for a past session
          OutlinedButton.icon(
            key: const ValueKey('bookAgainButton'),
            onPressed: widget.onBookAgain,
            icon: const Icon(Icons.replay_rounded, size: 18),
            label: const Text('Book again'),
          ),
        if (canRate)
          // "Rate Session" or "View Rating" button
          ElevatedButton.icon(
            key: const ValueKey('rateSessionButton'),
            onPressed: () => widget.onRate(peer),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
            ),
            icon: const Icon(Icons.star_rounded, size: 18),
            label: Text(
              widget.existingRating == null ? 'Rate Session' : 'View Rating',
            ),
          ),
        if (canManageAccepted)
          // "Reschedule" button
          OutlinedButton(
            key: const ValueKey('rescheduleSessionButton'),
            onPressed: widget.onReschedule,
            child: const Text('Reschedule'),
          ),
        if (canDecline || canManageAccepted)
          // "Cancel session" or "Decline" button
          TextButton(
            key: ValueKey(
              canManageAccepted
                  ? 'cancelSessionButton'
                  : 'declineSessionButton',
            ),
            onPressed: () => _runAction(
              canManageAccepted
                  ? _SessionAction.cancel
                  : _SessionAction.decline,
            ),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: Text(canManageAccepted ? 'Cancel session' : 'Decline'),
          ),
        if (canAccept)
          // "Accept" button
          ElevatedButton(
            key: const ValueKey('acceptSessionButton'),
            onPressed: () => _runAction(_SessionAction.accept),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
            ),
            child: const Text('Accept'),
          ),
      ],
    );
  }
}

/// Bottom sheet to propose a session: date, time, length and notes.
class _SessionProposalSheet extends StatefulWidget {
  const _SessionProposalSheet({
    required this.service,
    required this.request,
    this.rescheduledFromSessionId,
    this.existingSessions = const [],
    this.initialStart,
    this.initialDurationMinutes,
  });

  final CloudFirestoreService service;
  final SwapRequest request;
  final String? rescheduledFromSessionId;
  final List<ScheduledSession> existingSessions;
  final DateTime? initialStart;
  final int? initialDurationMinutes;

  @override
  State<_SessionProposalSheet> createState() => _SessionProposalSheetState();
}

class _SessionProposalSheetState extends State<_SessionProposalSheet> {
  final TextEditingController _notesController = TextEditingController();
  late DateTime _selectedDate;
  TimeOfDay _selectedTime = const TimeOfDay(hour: 17, minute: 0);
  int _durationMinutes = 60;
  int? _selectedOccurrenceIndex;
  String? _operationId;
  ({
    DateTime startsAt,
    int durationMinutes,
    String notes,
    String? rescheduledFromSessionId,
  })?
  _operationPayload;
  bool _submitting = false;
  String? _error;

  static const _durationOptions = [15, 30, 45, 60, 90, 120, 180, 240];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day + 1);
    final initialStart = widget.initialStart;
    if (initialStart != null) {
      _selectedDate = DateTime(
        initialStart.year,
        initialStart.month,
        initialStart.day,
      );
      _selectedTime = TimeOfDay.fromDateTime(initialStart);
    }
    final initialDuration = widget.initialDurationMinutes;
    if (initialDuration != null && _durationOptions.contains(initialDuration)) {
      _durationMinutes = initialDuration;
    }
  }

  /// Error prevention: another active session of mine that overlaps.
  ScheduledSession? _clashFor(DateTime? startsAtUtc) {
    if (startsAtUtc == null) return null;
    final endsAt = startsAtUtc.add(Duration(minutes: _durationMinutes));
    for (final session in widget.existingSessions) {
      final active =
          session.isOpenProposalAt(DateTime.now()) ||
          session.status == ScheduledSessionStatus.accepted;
      if (!active || session.id == widget.rescheduledFromSessionId) continue;
      if (session.startsAt.isBefore(endsAt) &&
          session.endsAt.isAfter(startsAtUtc)) {
        return session;
      }
    }
    return null;
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final latestDate = today.add(const Duration(days: 365));
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(today) ? today : _selectedDate,
      firstDate: today,
      lastDate: latestDate,
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(picked.year, picked.month, picked.day);
        _selectedOccurrenceIndex = null;
        _error = null;
      });
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedTime = picked;
        _selectedOccurrenceIndex = null;
        _error = null;
      });
    }
  }

  LocalTimeResolution get _localTimeResolution => resolveLocalTime(
    year: _selectedDate.year,
    month: _selectedDate.month,
    day: _selectedDate.day,
    hour: _selectedTime.hour,
    minute: _selectedTime.minute,
  );

  DateTime? get _selectedLocalStart {
    final candidates = _localTimeResolution.utcInstants;
    if (candidates.isEmpty) return null;
    if (candidates.length == 1) return candidates.single;
    final selectedIndex = _selectedOccurrenceIndex;
    if (selectedIndex == null ||
        selectedIndex < 0 ||
        selectedIndex >= candidates.length) {
      return null;
    }
    return candidates[selectedIndex];
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final resolution = _localTimeResolution;
    if (resolution.isNonexistent) {
      setState(() {
        _error = 'That local time does not exist because of a clock change.';
      });
      return;
    }
    if (resolution.isAmbiguous && _selectedOccurrenceIndex == null) {
      setState(() {
        _error = 'Choose which occurrence of this local time you mean.';
      });
      return;
    }
    final startsAtUtc = _selectedLocalStart;
    if (startsAtUtc == null) {
      setState(() {
        _error = 'Choose a valid local date and time.';
      });
      return;
    }
    if (!startsAtUtc.isAfter(DateTime.now().toUtc())) {
      setState(() {
        _error = 'That time has already passed. Choose a future date and time.';
      });
      return;
    }
    final clash = _clashFor(startsAtUtc);
    if (clash != null) {
      setState(() {
        _error = _clashMessage(clash);
      });
      return;
    }

    final payload = (
      startsAt: startsAtUtc,
      durationMinutes: _durationMinutes,
      notes: _notesController.text.trim(),
      rescheduledFromSessionId: widget.rescheduledFromSessionId,
    );
    if (_operationId == null || _operationPayload != payload) {
      _operationId = widget.service.newScheduledSessionOperationId();
      _operationPayload = payload;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.service.proposeScheduledSession(
        requestId: widget.request.id,
        operationId: _operationId!,
        startsAt: startsAtUtc,
        durationMinutes: _durationMinutes,
        notes: _notesController.text,
        rescheduledFromSessionId: widget.rescheduledFromSessionId,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = friendlyError(error, action: 'send this proposal');
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _dateLabel(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/'
      '${value.month.toString().padLeft(2, '0')}/${value.year}';

  @override
  Widget build(BuildContext context) {
    final resolution = _localTimeResolution;
    final selectedLocalStart = _selectedLocalStart;
    final clash = _clashFor(selectedLocalStart);
    return SafeArea(
      // Moves up with the keyboard
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        // Scrolls on a small phone
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Title
              Text(
                key: const ValueKey('sessionProposalTitle'),
                widget.rescheduledFromSessionId == null
                    ? 'Propose a session'
                    : 'Propose a new time',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              // The two skills
              Text(
                '${widget.request.offeredSkill} ↔ ${widget.request.requestedSkill}',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 18),
              // Date and time buttons side by side
              Row(
                children: [
                  Expanded(
                    // Date button; opens the calendar
                    child: OutlinedButton.icon(
                      key: const ValueKey('chooseSessionDateButton'),
                      onPressed: _submitting ? null : _pickDate,
                      icon: const Icon(Icons.calendar_today_outlined),
                      label: Text(_dateLabel(_selectedDate)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    // Time button; opens the clock
                    child: OutlinedButton.icon(
                      key: const ValueKey('chooseSessionTimeButton'),
                      onPressed: _submitting ? null : _pickTime,
                      icon: const Icon(Icons.access_time),
                      label: Text(_selectedTime.format(context)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (resolution.isNonexistent)
                // Notice when the clock change skips this time
                Text(
                  'This local time does not exist because the clock moves forward.',
                  style: TextStyle(color: AppColors.error, fontSize: 11),
                )
              else if (resolution.isAmbiguous) ...[
                // Notice when the clock change repeats this time
                Text(
                  'This local time occurs twice. Choose the intended occurrence.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 8),
                // Lets the user choose which of the two is meant
                DropdownButtonFormField<int>(
                  key: const ValueKey('sessionTimeOccurrenceDropdown'),
                  value: _selectedOccurrenceIndex,
                  decoration: const InputDecoration(
                    labelText: 'Time occurrence',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (
                      var index = 0;
                      index < resolution.utcInstants.length;
                      index++
                    )
                      DropdownMenuItem(
                        value: index,
                        child: Text(
                          'Occurrence ${index + 1} · '
                          '${_timeZoneLabel(resolution.utcInstants[index].toLocal())}',
                        ),
                      ),
                  ],
                  onChanged: _submitting
                      ? null
                      : (value) {
                          setState(() {
                            _selectedOccurrenceIndex = value;
                            _error = null;
                          });
                        },
                ),
              ] else
                // Which time zone is used
                Text(
                  'Times are shown in your time zone: '
                  '${_timeZoneLabel(selectedLocalStart!.toLocal())}. '
                  'Your partner sees it in theirs.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              if (resolution.isAmbiguous && selectedLocalStart != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  // The chosen occurrence
                  child: Text(
                    'Selected: ${_timeZoneLabel(selectedLocalStart.toLocal())}. '
                    'Your partner sees it in their time zone.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ),
              if (clash != null) ...[
                const SizedBox(height: 8),
                // Warning when this overlaps another session
                Row(
                  key: const ValueKey('doubleBookingWarning'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Warning icon
                    Icon(
                      Icons.event_busy_outlined,
                      color: AppColors.error,
                      size: 18,
                      semanticLabel: 'Time conflict',
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      // Warning text
                      child: Text(
                        _clashMessage(clash),
                        style: TextStyle(
                          color: AppColors.error,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              // Drop-down for the length
              DropdownButtonFormField<int>(
                key: const ValueKey('sessionDurationDropdown'),
                value: _durationMinutes,
                decoration: const InputDecoration(
                  labelText: 'Duration',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final minutes in _durationOptions)
                    DropdownMenuItem(
                      value: minutes,
                      child: Text('$minutes minutes'),
                    ),
                ],
                onChanged: _submitting
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _durationMinutes = value);
                        }
                      },
              ),
              const SizedBox(height: 14),
              // Notes (optional)
              TextField(
                key: const ValueKey('sessionNotesInput'),
                controller: _notesController,
                maxLength: ScheduledSession.maxNotesLength,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'What would you like to cover?',
                  border: OutlineInputBorder(),
                ),
                enabled: !_submitting,
              ),
              if (_error != null && _error != _clashMessageOrNull(clash)) ...[
                const SizedBox(height: 4),
                Text(_error!, style: TextStyle(color: AppColors.error)),
              ],
              const SizedBox(height: 12),
              // Cancel and Send buttons
              Row(
                children: [
                  // "Cancel" button
                  TextButton(
                    key: const ValueKey('cancelSessionProposalButton'),
                    onPressed: _submitting
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: _submitButton()),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _clashMessageOrNull(ScheduledSession? clash) =>
      clash == null ? null : _clashMessage(clash);

  String _clashMessage(ScheduledSession clash) =>
      'Double booking: this overlaps your ${_appStatusFor(clash).label.toLowerCase()} '
      'session on ${_dateLabelLong(clash.startsAt)} at '
      '${_timeLabel(clash.startsAt)} (${clash.durationMinutes} min). '
      'Pick another time or a shorter length.';

  /// "Send proposal" button.
  Widget _submitButton() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            key: const ValueKey('submitSessionProposalButton'),
            onPressed: _submitting ? null : _submit,
            // Spinner while sending, otherwise the send icon
            icon: _submitting
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.textPrimary,
                    ),
                  )
                : const Icon(Icons.send_outlined),
            label: Text(_submitting ? 'Sending...' : 'Send proposal'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
      ],
    );
  }
}

AppStatus _appStatusFor(ScheduledSession session) {
  if (session.isCompletedAt(DateTime.now().toUtc())) return AppStatus.completed;
  if (session.isExpiredAt(DateTime.now())) return AppStatus.expired;
  return switch (session.status) {
    ScheduledSessionStatus.pending => AppStatus.pending,
    ScheduledSessionStatus.accepted => AppStatus.accepted,
    ScheduledSessionStatus.declined => AppStatus.declined,
    ScheduledSessionStatus.cancelled => AppStatus.cancelled,
  };
}

String _dateLabelLong(DateTime value) => _dateLabel(value);

String _dateLabel(DateTime value) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = value.toLocal();
  return '${weekdays[local.weekday - 1]}, ${months[local.month - 1]} '
      '${local.day}, ${local.year}';
}

String _timeLabel(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${local.hour >= 12 ? 'PM' : 'AM'}';
}

String _timeZoneLabel(DateTime value) {
  final offset = value.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final absolute = offset.abs();
  final hours = absolute.inHours.toString().padLeft(2, '0');
  final minutes = (absolute.inMinutes % 60).toString().padLeft(2, '0');
  return '${value.timeZoneName} (UTC$sign$hours:$minutes)';
}

/// Thrown when a session would overlap an accepted one.
class _DoubleBookingException implements Exception {
  const _DoubleBookingException(this.message);

  final String message;
}
