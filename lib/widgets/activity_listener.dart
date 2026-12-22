import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../models/conversation.dart';
import '../models/scheduled_session.dart';
import '../models/swap_request.dart';
import '../models/user_session.dart';
import '../screens/call_screen.dart';
import '../services/app_activity.dart';
import '../services/call_controller.dart';
import '../services/call_service.dart';
import '../services/cloud_firestore_services.dart';
import '../services/device_bridge.dart';
import '../services/incoming_calls.dart';
import '../services/presence.dart';
import '../services/push_notifications.dart';
import '../services/session_reminders.dart';
import '../services/user_preferences.dart';

final appNavigatorKey = GlobalKey<NavigatorState>();
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Finds items that appeared since the previous snapshot. The first snapshot
/// is what already existed, so it announces nothing.
class NewItemTracker {
  Set<String>? _known;

  Set<String> newIn(Iterable<String> ids) {
    final current = ids.toSet();
    final added = _known == null ? <String>{} : current.difference(_known!);
    _known = current;
    return added;
  }
}

/// Keeps the open app live: feeds [AppActivity], rings for calls,
/// announces what is new, and opens the right screen from a notification.
class ActivityListener extends StatefulWidget {
  const ActivityListener({super.key, required this.child});

  final Widget child;

  static AppRoute? _pendingRoute;

  /// Opens the screen of a notification that started the app. Home calls this
  /// once the user is signed in.
  static void openPendingRoute() {
    final route = _pendingRoute;
    _pendingRoute = null;
    if (route != null) _open(route);
  }

  static void _open(AppRoute route) {
    if (UserSession.userId == null) {
      _pendingRoute = route;
      return;
    }
    appNavigatorKey.currentState?.pushNamed(
      route.name,
      arguments: route.argument,
    );
  }

  @override
  State<ActivityListener> createState() => _ActivityListenerState();
}

class _ActivityListenerState extends State<ActivityListener> {
  final List<StreamSubscription<Object?>> _appSubscriptions = [];
  final List<StreamSubscription<Object?>> _userSubscriptions = [];
  Timer? _retry;
  String? _uid;

  static const AppRoute _requestsRoute = (
    name: '/swap-requests',
    argument: null,
  );
  static const AppRoute _scheduleRoute = (name: '/schedule', argument: null);

  // Kept while reconnecting, so nothing is announced twice.
  late NewItemTracker _requests, _answers, _sessions, _messages;

  @override
  void initState() {
    super.initState();
    if (Firebase.apps.isEmpty) return;
    _appSubscriptions.add(
      FirebaseAuth.instance.userChanges().listen((user) {
        final uid = user != null && user.emailVerified ? user.uid : null;
        if (uid == _uid) return;
        _uid = uid;
        _requests = NewItemTracker();
        _answers = NewItemTracker();
        _sessions = NewItemTracker();
        _messages = NewItemTracker();
        _restart();
        if (uid != null) {
          unawaited(PushNotifications.instance.restore());
          Presence.instance.start();
        } else {
          unawaited(Presence.instance.stop());
          unawaited(SessionReminders.instance.clear());
        }
      }),
    );
    unawaited(SessionReminders.instance.restore());
    SessionReminders.instance.onDue = (reminder) =>
        _announce('${reminder.title}.', _scheduleRoute);
    unawaited(
      DeviceBridge.onReminderTapped(
        () => ActivityListener._open(_scheduleRoute),
      ),
    );
    unawaited(IncomingCalls.instance.start());
    if (PushNotifications.instance.supported) _listenForNotifications();
  }

  void _listenForNotifications() {
    // Nothing listens for messages while the app is open: the live updates
    // below already announce everything a push would.
    _appSubscriptions.add(
      FirebaseMessaging.onMessageOpenedApp.listen(_openNotification),
    );
    unawaited(
      FirebaseMessaging.instance.getInitialMessage().then((message) {
        if (message != null) _openNotification(message);
      }),
    );
  }

  void _openNotification(RemoteMessage message) {
    final route = routeForNotification(message.data);
    if (route != null) ActivityListener._open(route);
  }

  void _stop() {
    _retry?.cancel();
    for (final subscription in _userSubscriptions) {
      unawaited(subscription.cancel());
    }
    _userSubscriptions.clear();
  }

  void _restart() {
    _stop();
    final activity = AppActivity.instance;
    final uid = _uid;
    if (activity.uid != uid) activity.reset(uid);
    if (uid == null) return;

    final service = CloudFirestoreService();
    final calls = CallService();
    _userSubscriptions
      ..add(
        service.watchIncomingRequests().listen((items) {
          activity.update(incoming: items);
          _announceNew(
            service,
            _requests,
            {
              for (final item in items)
                if (item.status == SwapRequestStatus.pending)
                  item.id: item.senderUid,
            },
            (_, name) => NotificationText.request(name),
            (_) => _requestsRoute,
          );
        }, onError: _onError),
      )
      ..add(
        service.watchOutgoingRequests().listen((items) {
          activity.update(outgoing: items);
          final byKey = {
            for (final item in items)
              if (item.status != SwapRequestStatus.pending)
                '${item.id}-${item.status.name}': item,
          };
          _announceNew(
            service,
            _answers,
            {
              for (final MapEntry(:key, :value) in byKey.entries)
                key: value.receiverUid,
            },
            (key, name) => byKey[key]!.status == SwapRequestStatus.accepted
                ? NotificationText.accepted(name)
                : NotificationText.declined(name),
            (key) => byKey[key]!.status == SwapRequestStatus.accepted
                ? (name: '/chat', argument: byKey[key]!.id)
                : _requestsRoute,
          );
        }, onError: _onError),
      )
      ..add(
        service.watchScheduledSessions().listen((items) {
          activity.update(sessions: items);
          unawaited(
            SessionReminders.instance.sync(
              uid: uid,
              sessions: items,
              nameOf: (partner) async =>
                  (await service.getPublicProfile(partner))?.name,
            ),
          );
          final now = DateTime.now();
          final byId = {
            for (final item in items)
              if (item.status == ScheduledSessionStatus.pending &&
                  item.proposedByUid != uid &&
                  item.startsAt.isAfter(now))
                item.id: item,
          };
          _announceNew(
            service,
            _sessions,
            {
              for (final MapEntry(:key, :value) in byId.entries)
                key: value.proposedByUid,
            },
            (id, name) => NotificationText.session(name, byId[id]!.startsAt),
            (_) => _scheduleRoute,
          );
        }, onError: _onError),
      )
      ..add(
        service.watchConversations().listen((items) {
          activity.update(conversations: items);
          final byKey = <String, Conversation>{
            for (final item in items)
              if (item.unreadFor(uid) > 0 &&
                  item.lastMessage != null &&
                  item.lastMessage!.senderUid != uid)
                item.lastMessage!.id: item,
          };
          _announceNew(
            service,
            _messages,
            {
              for (final MapEntry(:key, :value) in byKey.entries)
                if (value.id != activity.openChatId) key: value.otherUid(uid)!,
            },
            (key, name) => key.startsWith('call_')
                ? NotificationText.missedCall(name)
                : NotificationText.message(name, byKey[key]!.lastMessage!.text),
            (key) => (name: '/chat', argument: byKey[key]!.id),
            known: byKey.keys,
          );
        }, onError: _onError),
      )
      ..add(
        calls.watchIncomingCalls().listen((items) {
          for (final call in items) {
            unawaited(_ring(call, service));
          }
        }, onError: _onError),
      )
      // Only the notification list needs these two, so a problem with them
      // must not interrupt the rest.
      ..add(
        calls.watchMissedCalls().listen(
          (items) => activity.update(missedCalls: items),
          onError: (Object error) => debugPrint('Missed calls: $error'),
        ),
      )
      ..add(
        service.watchNotificationsSeenAt().listen(
          activity.updateSeenAt,
          onError: (Object error) => debugPrint('Notifications seen: $error'),
        ),
      )
      ..add(
        service.watchAllSessionRatings().listen(
          (items) => activity.update(ratings: items),
          onError: (Object error) => debugPrint('Session ratings: $error'),
        ),
      );
  }

  /// Announces items that were not in the previous snapshot. [people] holds
  /// whose name belongs to each new item.
  void _announceNew(
    CloudFirestoreService service,
    NewItemTracker tracker,
    Map<String, String> people,
    String Function(String id, String name) text,
    AppRoute Function(String id) route, {
    Iterable<String>? known,
  }) {
    for (final id in tracker.newIn(known ?? people.keys)) {
      final person = people[id];
      if (person == null || UserPreferences.instance.isBlocked(person)) {
        continue;
      }
      unawaited(() async {
        String? name;
        try {
          name = (await service.getPublicProfile(person))?.name;
        } catch (error) {
          debugPrint('Announced without a name: $error');
        }
        if (mounted) _announce(text(id, name ?? 'A student'), route(id));
      }());
    }
  }

  void _onError(Object error) {
    // Usually brief: offline, or the sign-in token is still being refreshed.
    debugPrint('Live updates paused: $error');
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 10), _restart);
  }

  Future<void> _ring(Call call, CloudFirestoreService service) async {
    if (UserPreferences.instance.isBlocked(call.callerUid)) return;
    // Already in a call: let this one ring out as missed.
    if (CallScreen.isOpen) return;
    CallScreen.isOpen = true;
    unawaited(CallService().markReached(call.id));
    // The call may have started the app. Splash replaces whatever is on top
    // of it, so wait until sign-in is restored.
    while (UserSession.userId == null && mounted && call.isFresh) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    String name = 'Your swap partner';
    String? image;
    try {
      final caller = await service
          .getPublicProfile(call.callerUid)
          .timeout(const Duration(seconds: 2));
      name = caller?.name ?? name;
      image = caller?.image;
    } catch (error) {
      debugPrint('Caller profile unavailable: $error');
    }
    final navigator = appNavigatorKey.currentState;
    if (!mounted || navigator == null || UserSession.userId == null) {
      CallScreen.isOpen = false;
      return;
    }
    unawaited(
      IncomingCalls.instance
          .announce(call, name, image)
          .catchError((Object error) => debugPrint('Not ringing: $error')),
    );
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => CallScreen(
            controller: WebRtcCallController.incoming(call),
            peerName: name,
            peerImage: image,
          ),
        ),
      ),
    );
  }

  void _announce(String text, AppRoute? route) {
    appMessengerKey.currentState?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(text),
        action: route == null
            ? null
            : SnackBarAction(
                label: 'View',
                onPressed: () => ActivityListener._open(route),
              ),
      ),
    );
  }

  @override
  void dispose() {
    _stop();
    for (final subscription in _appSubscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
