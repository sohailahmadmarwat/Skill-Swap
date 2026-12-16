import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../models/scheduled_session.dart';
import '../models/swap_request.dart';
import '../models/user_session.dart';
import '../screens/call_screen.dart';
import '../services/call_controller.dart';
import '../services/call_service.dart';
import '../services/cloud_firestore_services.dart';
import '../services/device_bridge.dart';
import '../services/push_notifications.dart';
import '../services/session_reminders.dart';
import '../services/user_preferences.dart';

final appNavigatorKey = GlobalKey<NavigatorState>();
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Things waiting for this user's answer, shown as counts in the menu.
class AppActivity extends ChangeNotifier {
  AppActivity._();

  static final AppActivity instance = AppActivity._();

  int pendingRequests = 0;
  int pendingSessions = 0;

  int get total => pendingRequests + pendingSessions;

  void update({int? requests, int? sessions}) {
    pendingRequests = requests ?? pendingRequests;
    pendingSessions = sessions ?? pendingSessions;
    notifyListeners();
  }
}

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

/// Keeps the open app live: rings for calls, announces new requests and
/// session proposals, and opens the right screen from a notification.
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

  @override
  void initState() {
    super.initState();
    if (Firebase.apps.isEmpty) return;
    _appSubscriptions.add(
      FirebaseAuth.instance.userChanges().listen((user) {
        final uid = user != null && user.emailVerified ? user.uid : null;
        if (uid == _uid) return;
        _uid = uid;
        _restart();
        if (uid != null) {
          unawaited(PushNotifications.instance.restore());
        } else {
          unawaited(SessionReminders.instance.clear());
        }
      }),
    );
    const schedule = (name: '/schedule', argument: null);
    unawaited(SessionReminders.instance.restore());
    SessionReminders.instance.onDue = (reminder) =>
        _announce('${reminder.title}.', schedule);
    unawaited(
      DeviceBridge.onReminderTapped(() => ActivityListener._open(schedule)),
    );
    if (PushNotifications.instance.supported) _listenForNotifications();
  }

  void _listenForNotifications() {
    _appSubscriptions
      ..add(
        FirebaseMessaging.onMessageOpenedApp.listen(
          (message) => _openNotification(message),
        ),
      )
      ..add(
        FirebaseMessaging.onMessage.listen((message) {
          // Requests, sessions and calls are already announced live below.
          const types = {'message', 'request_answered', 'missed_call'};
          final notification = message.notification;
          if (notification == null || !types.contains(message.data['type'])) {
            return;
          }
          _announce(
            [notification.title, notification.body].nonNulls.join(': '),
            routeForNotification(message.data),
          );
        }),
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
    AppActivity.instance.update(requests: 0, sessions: 0);
    final uid = _uid;
    if (uid == null) return;

    final service = CloudFirestoreService();
    final requests = NewItemTracker();
    final sessions = NewItemTracker();
    _userSubscriptions
      ..add(
        service.watchIncomingRequests().listen((items) {
          final pending = items
              .where((item) => item.status == SwapRequestStatus.pending)
              .map((item) => item.id);
          AppActivity.instance.update(requests: pending.length);
          if (requests.newIn(pending).isNotEmpty) {
            _announce('You have a new swap request.', (
              name: '/swap-requests',
              argument: null,
            ));
          }
        }, onError: _onError),
      )
      ..add(
        service.watchScheduledSessions().listen((items) {
          final now = DateTime.now();
          unawaited(
            SessionReminders.instance.sync(
              uid: uid,
              sessions: items,
              nameOf: (partner) async =>
                  (await service.getPublicProfile(partner))?.name,
            ),
          );
          final pending = items
              .where(
                (item) =>
                    item.status == ScheduledSessionStatus.pending &&
                    item.proposedByUid != uid &&
                    item.startsAt.isAfter(now),
              )
              .map((item) => item.id);
          AppActivity.instance.update(sessions: pending.length);
          if (sessions.newIn(pending).isNotEmpty) {
            _announce('You have a new session proposal.', (
              name: '/schedule',
              argument: null,
            ));
          }
        }, onError: _onError),
      )
      ..add(
        CallService().watchIncomingCalls().listen((calls) {
          for (final call in calls) {
            unawaited(_ring(call, service));
          }
        }, onError: _onError),
      );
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
    String name = 'Your swap partner';
    String? image;
    try {
      final caller = await service.getPublicProfile(call.callerUid);
      name = caller?.name ?? name;
      image = caller?.image;
    } catch (error) {
      debugPrint('Caller profile unavailable: $error');
    }
    final navigator = appNavigatorKey.currentState;
    if (!mounted || navigator == null) {
      CallScreen.isOpen = false;
      return;
    }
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
