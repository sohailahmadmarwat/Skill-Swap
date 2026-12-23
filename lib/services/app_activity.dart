import 'package:flutter/material.dart';

import '../models/account_state.dart';
import '../models/conversation.dart';
import '../models/scheduled_session.dart';
import '../models/session_rating.dart';
import '../models/swap_request.dart';
import '../utils/dates.dart';
import 'call_service.dart';
import 'push_notifications.dart';
import 'user_preferences.dart';

/// Where this user and another student stand.
enum Relation { none, pending, respond, connected }

/// One line behind the notification bell. [text] needs the other name.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.otherUid,
    required this.time,
    required this.icon,
    required this.text,
    required this.route,
    this.detail,
  });

  final String id;
  final String otherUid;
  final DateTime time;
  final IconData icon;
  final String Function(String name) text;
  final String? detail;
  final AppRoute route;
}

/// Everything live about the signed-in user, kept up to date by
/// ActivityListener. Badges, buttons and the notification list all read it, so
/// they cannot disagree and no screen needs its own listener for them.
class AppActivity extends ChangeNotifier {
  AppActivity._();

  static final AppActivity instance = AppActivity._();

  String? _uid;
  String? get uid => _uid;
  List<SwapRequest> _incoming = const [];
  List<SwapRequest> _outgoing = const [];
  List<ScheduledSession> _sessions = const [];
  List<Conversation> _conversations = const [];
  List<Call> _missedCalls = const [];
  List<SessionRating> _ratings = const [];
  DateTime? _seenAt;
  bool _seenLoaded = false;
  DateTime? _clearedAt;
  Set<String> _dismissed = const {};
  Map<String, DateTime> _clearedChats = const {};

  /// When this student last opened the notification list.
  DateTime? get notificationsSeenAt => _seenAt;

  /// The chat on screen. Its messages are read, not announced.
  String? openChatId;

  void reset(String? uid) {
    _uid = uid;
    _incoming = _outgoing = const [];
    _sessions = const [];
    _conversations = const [];
    _missedCalls = const [];
    _ratings = const [];
    _seenAt = null;
    _seenLoaded = false;
    _clearedAt = null;
    _dismissed = const {};
    _clearedChats = const {};
    notifyListeners();
  }

  void update({
    List<SwapRequest>? incoming,
    List<SwapRequest>? outgoing,
    List<ScheduledSession>? sessions,
    List<Conversation>? conversations,
    List<Call>? missedCalls,
    List<SessionRating>? ratings,
  }) {
    _incoming = incoming ?? _incoming;
    _outgoing = outgoing ?? _outgoing;
    _sessions = sessions ?? _sessions;
    _conversations = conversations ?? _conversations;
    _missedCalls = missedCalls ?? _missedCalls;
    _ratings = ratings ?? _ratings;
    notifyListeners();
  }

  void updateAccountState(AccountState state) {
    _seenAt = state.seenAt;
    _seenLoaded = true;
    // A change made on this device has no server time yet; until it arrives,
    // the time set below in clearNotifications or clearChat is kept.
    _clearedAt = state.isClearing
        ? _clearedAt ?? DateTime.now()
        : state.clearedAt;
    _dismissed = state.dismissed;
    _clearedChats = {
      for (final MapEntry(:key, :value) in state.clearedChats.entries)
        key: value ?? _clearedChats[key] ?? DateTime.now(),
    };
    notifyListeners();
  }

  // ------------------------------------ clearing notifications and chats

  // These change the screen at once. CloudFirestoreService saves the same
  // change, and updateAccountState then confirms it.

  void dismissNotification(String id) {
    _dismissed = {..._dismissed, id};
    notifyListeners();
  }

  void restoreNotification(String id) {
    _dismissed = {..._dismissed}..remove(id);
    notifyListeners();
  }

  void clearNotifications() {
    _clearedAt = _latest(notifications.firstOrNull?.time);
    notifyListeners();
  }

  /// Puts back what [clearNotifications] removed, when it was not saved.
  void restoreNotifications(DateTime? clearedAt) {
    _clearedAt = clearedAt;
    notifyListeners();
  }

  DateTime? get notificationsClearedAt => _clearedAt;

  /// Hides a chat and its messages so far. [lastActivity] is its newest one.
  void clearChat(String requestId, DateTime lastActivity) {
    _clearedChats = {..._clearedChats, requestId: _latest(lastActivity)};
    notifyListeners();
  }

  /// Puts back what [clearChat] hid, when it was not saved.
  void restoreChat(String requestId, DateTime? clearedAt) {
    _clearedChats = {..._clearedChats}..remove(requestId);
    if (clearedAt != null) _clearedChats[requestId] = clearedAt;
    notifyListeners();
  }

  /// Messages of this chat up to this moment were deleted by the student.
  DateTime? chatClearedAt(String? requestId) => _clearedChats[requestId];

  /// True for a deleted chat, until something new happens in it.
  bool isChatDeleted(Conversation item) {
    final clearedAt = _clearedChats[item.requestId];
    return clearedAt != null && !item.updatedAt.isAfter(clearedAt);
  }

  /// Now, or [time] when this device's clock is behind the server's.
  static DateTime _latest(DateTime? time) {
    final now = DateTime.now();
    return time != null && time.isAfter(now) ? time : now;
  }

  static bool _visible(String? uid) =>
      uid != null && !UserPreferences.instance.isBlocked(uid);

  int get pendingRequests => _incoming
      .where(
        (item) =>
            item.status == SwapRequestStatus.pending &&
            _visible(item.senderUid),
      )
      .length;

  int get pendingSessions {
    final now = DateTime.now();
    return _sessions
        .where(
          (item) =>
              item.status == ScheduledSessionStatus.pending &&
              item.proposedByUid != _uid &&
              item.startsAt.isAfter(now),
        )
        .length;
  }

  int get unreadMessages => _conversations
      .where((item) => _visible(item.otherUid(_uid)) && !isChatDeleted(item))
      .fold(0, (sum, item) => sum + item.unreadFor(_uid));

  int get unreadNotifications {
    if (!_seenLoaded) return 0;
    final seen = _seenAt;
    return notifications
        .where((item) => seen == null || item.time.isAfter(seen))
        .length;
  }

  /// Live average rating and count for [uid] from persisted session ratings.
  RatingSummary ratingSummaryFor(String? uid) {
    if (uid == null || uid.isEmpty) {
      return const RatingSummary(average: 0, count: 0);
    }
    return RatingSummary.fromRatings(
      _ratings.where((item) => item.revieweeUid == uid),
    );
  }

  /// Ratings submitted by the signed-in user, newest first.
  List<SessionRating> get mySubmittedRatings => _uid == null
      ? const []
      : _ratings
            .where((item) => item.reviewerUid == _uid)
            .toList(growable: false);

  SessionRating? myRatingForSession(String sessionId) {
    if (_uid == null) return null;
    return _ratings
        .where(
          (item) => item.reviewerUid == _uid && item.sessionId == sessionId,
        )
        .firstOrNull;
  }

  SessionRating? myRatingForSwap(String requestId) =>
      myRatingForSession(SessionRating.swapSessionId(requestId));

  /// Accepted swaps involving the signed-in user, newest first.
  List<SwapRequest> get acceptedSwaps {
    final byId = <String, SwapRequest>{};
    for (final item in [..._incoming, ..._outgoing]) {
      if (item.status != SwapRequestStatus.accepted) continue;
      final other = item.senderUid == _uid ? item.receiverUid : item.senderUid;
      if (!_visible(other)) continue;
      byId[item.id] = item;
    }
    final list = byId.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  /// Completed accepted sessions involving the signed-in user, newest first.
  List<ScheduledSession> get completedSessions {
    final now = DateTime.now().toUtc();
    final list = _sessions.where((item) {
      if (!item.isCompletedAt(now)) return false;
      final other = item.participantUids
          .where((uid) => uid != _uid)
          .firstOrNull;
      return _visible(other);
    }).toList()..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    return list;
  }

  /// Accepted swaps and completed sessions the signed-in user has not rated.
  int get unratedCount =>
      acceptedSwaps.where((item) => myRatingForSwap(item.id) == null).length +
      completedSessions
          .where((item) => myRatingForSession(item.id) == null)
          .length;

  /// The newest request that still counts between the two students. An accepted
  /// one always wins.
  SwapRequest? requestWith(String? uid) {
    if (uid == null) return null;
    final open =
        [
            ..._incoming.where((item) => item.senderUid == uid),
            ..._outgoing.where((item) => item.receiverUid == uid),
          ].where((item) => item.status != SwapRequestStatus.rejected).toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return open
            .where((item) => item.status == SwapRequestStatus.accepted)
            .firstOrNull ??
        open.firstOrNull;
  }

  /// An open chat that is already known, so it can be shown without waiting.
  Conversation? conversation(String? requestId) =>
      _conversations.where((item) => item.requestId == requestId).firstOrNull;

  Relation relationWith(String? uid) {
    final request = requestWith(uid);
    if (request == null) return Relation.none;
    if (request.status == SwapRequestStatus.accepted) return Relation.connected;
    return request.senderUid == uid ? Relation.respond : Relation.pending;
  }

  List<AppNotification> get notifications {
    const requests = (name: '/swap-requests', argument: null);
    const schedule = (name: '/schedule', argument: null);
    final items =
        <AppNotification>[
              for (final item in _incoming)
                if (item.status == SwapRequestStatus.pending)
                  AppNotification(
                    id: 'request-${item.id}',
                    otherUid: item.senderUid,
                    time: item.createdAt,
                    icon: Icons.person_add_alt_1_outlined,
                    text: NotificationText.request,
                    route: requests,
                  ),
              for (final item in _outgoing)
                if (item.status != SwapRequestStatus.pending)
                  AppNotification(
                    id: 'answer-${item.id}',
                    otherUid: item.receiverUid,
                    time: item.updatedAt,
                    icon: item.status == SwapRequestStatus.accepted
                        ? Icons.check_circle_outline
                        : Icons.cancel_outlined,
                    text: item.status == SwapRequestStatus.accepted
                        ? NotificationText.accepted
                        : NotificationText.declined,
                    route: item.status == SwapRequestStatus.accepted
                        ? (name: '/chat', argument: item.id)
                        : requests,
                  ),
              for (final item in _sessions)
                if ((item.status != ScheduledSessionStatus.pending ||
                        item.proposedByUid != _uid) &&
                    !item.isExpiredAt(DateTime.now()))
                  AppNotification(
                    id: 'session-${item.id}-${item.status.name}',
                    otherUid: item.participantUids.firstWhere(
                      (uid) => uid != _uid,
                    ),
                    time: item.updatedAt,
                    icon: Icons.event_available_outlined,
                    text: (name) =>
                        NotificationText.session(name, item.startsAt),
                    detail: switch (item.status) {
                      ScheduledSessionStatus.pending =>
                        'Waiting for your answer',
                      ScheduledSessionStatus.accepted => 'Confirmed',
                      ScheduledSessionStatus.declined => 'Declined',
                      ScheduledSessionStatus.cancelled => 'Cancelled',
                    },
                    route: schedule,
                  ),
              for (final item in _missedCalls)
                AppNotification(
                  id: 'call-${item.id}',
                  otherUid: item.callerUid,
                  time: item.createdAt,
                  icon: Icons.phone_missed_outlined,
                  text: NotificationText.missedCall,
                  route: (name: '/chat', argument: item.requestId),
                ),
            ]
            .where((item) => _visible(item.otherUid) && !_isCleared(item))
            .toList()
          ..sort((a, b) => b.time.compareTo(a.time));
    return items.take(50).toList(growable: false);
  }

  bool _isCleared(AppNotification item) {
    final clearedAt = _clearedAt;
    return _dismissed.contains(item.id) ||
        (clearedAt != null && !item.time.isAfter(clearedAt));
  }
}

/// The same wording in the app and in push/src/notifications.js.
abstract final class NotificationText {
  static String request(String name) => '$name wants to swap skills with you';
  static String accepted(String name) =>
      '$name accepted your request. Say hello!';
  static String declined(String name) => "$name can't swap right now";
  static String sent(String name) => 'Request sent to $name';
  static String message(String name, String preview) => '$name: $preview';
  static String session(String name, DateTime startsAt) =>
      'Session with $name on ${shortDate(startsAt)} at ${clockTime(startsAt)}';
  static String reminder(String name) =>
      'Your session with $name starts in 15 minutes';
  static String missedCall(String name) => 'Missed call from $name';
}
