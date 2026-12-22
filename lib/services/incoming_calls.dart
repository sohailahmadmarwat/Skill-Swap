import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';

import '../firebase_options.dart';
import 'call_service.dart';
import 'device_bridge.dart';
import 'ringtone.dart';

/// Runs without the app being open, when a push arrives.
@pragma('vm:entry-point')
Future<void> onBackgroundPush(RemoteMessage message) async {
  final id = message.data['callId'];
  if (!DeviceBridge.isAndroid || id is! String || id.isEmpty) return;
  // Decline must work while the app is closed, so this has to be ready first.
  await FlutterCallkitIncoming.onBackgroundMessage(onClosedAppCallEvent);
  if (message.data['type'] != 'call') {
    await FlutterCallkitIncoming.endCall(id);
    return;
  }
  final sentAt = message.sentTime;
  if (sentAt != null && DateTime.now().difference(sentAt) > Call.ringTime) {
    return;
  }
  await IncomingCalls.ring(
    id: id,
    name: '${message.data['name'] ?? 'SkillSwap'}',
    image: message.data['image'] as String?,
    video: message.data['video'] == 'true',
  );
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    // The caller's screen changes from "Calling" to "Ringing".
    await CallService().markReached(id);
  } catch (error) {
    debugPrint('Call not marked as reached: $error');
  }
}

/// Decline pressed on the phone's call screen while the app is closed.
@pragma('vm:entry-point')
Future<void> onClosedAppCallEvent(CallEvent event) async {
  if (event is! CallEventActionCallDecline) return;
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
  await CallService().declineIfRinging(event.callKitParams.id);
}

/// The phone's own incoming-call screen, used while SkillSwap is closed or in
/// the background, and the ringtone while it is open.
class IncomingCalls extends ChangeNotifier {
  IncomingCalls._();

  static final IncomingCalls instance = IncomingCalls._();

  StreamSubscription<CallEvent?>? _events;
  Timer? _overLockTimer;

  /// Calls answered or declined on the phone's call screen.
  String? _accepted;
  String? _declined;

  /// Closing that screen ourselves is reported as "declined" too.
  final Set<String> _closing = {};

  bool isAccepted(String? callId) => callId != null && callId == _accepted;
  bool isDeclined(String? callId) => callId != null && callId == _declined;

  Future<void> start() async {
    if (!DeviceBridge.isAndroid || _events != null) return;
    _events = FlutterCallkitIncoming.onEvent.listen(
      _onEvent,
      onError: (Object error) => debugPrint('Call screen: $error'),
    );
    try {
      FirebaseMessaging.onBackgroundMessage(onBackgroundPush);
      // Accept may be what started the app.
      for (final call in await FlutterCallkitIncoming.activeCalls()) {
        if (call.isAccepted) _accept(call.id);
      }
    } catch (error) {
      debugPrint('Closed-app calls unavailable: $error');
    }
  }

  void _onEvent(CallEvent? event) {
    switch (event) {
      case CallEventActionCallAccept(:final callKitParams):
        _accept(callKitParams.id);
      case CallEventActionCallDecline(:final callKitParams):
        final id = callKitParams.id;
        if (_closing.remove(id)) return;
        _declined = id;
        notifyListeners();
        unawaited(
          CallService()
              .declineIfRinging(id)
              .catchError((Object error) => debugPrint('Decline: $error')),
        );
      default:
    }
  }

  void _accept(String id) {
    _accepted = id;
    // The call screen must be usable before the phone is unlocked.
    unawaited(DeviceBridge.showOverLock(true));
    _overLockTimer?.cancel();
    _overLockTimer = Timer(const Duration(seconds: 45), () {
      if (_accepted == id) unawaited(DeviceBridge.showOverLock(false));
    });
    unawaited(_close(id));
    notifyListeners();
  }

  /// Rings for a call that arrived while this app is running.
  Future<void> announce(Call call, String name, String? image) async {
    if (isAccepted(call.id) || isDeclined(call.id)) return;
    final inFront =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (inFront || !DeviceBridge.isAndroid) {
      await Ringtone.start();
      return;
    }
    final known = await FlutterCallkitIncoming.activeCalls();
    if (known.any((item) => item.id == call.id)) return;
    await ring(id: call.id, name: name, image: image, video: call.video);
  }

  /// Answered, declined or over: nothing may ring any more.
  Future<void> stop(String callId) async {
    await Ringtone.stop();
    if (DeviceBridge.isAndroid) await _close(callId);
  }

  /// The call is finished, so the lock screen protects the app again.
  Future<void> finished() async {
    _overLockTimer?.cancel();
    if (DeviceBridge.isAndroid) await DeviceBridge.showOverLock(false);
  }

  Future<void> _close(String id) async {
    final open = await FlutterCallkitIncoming.activeCalls();
    final call = open.where((item) => item.id == id).firstOrNull;
    if (call == null) return;
    if (!call.isAccepted && !isAccepted(id)) _closing.add(id);
    await FlutterCallkitIncoming.endCall(id);
  }

  static Future<void> ring({
    required String id,
    required String name,
    required bool video,
    String? image,
  }) => FlutterCallkitIncoming.showCallkitIncoming(
    CallKitParams(
      id: id,
      nameCaller: name,
      appName: 'SkillSwap',
      avatar: image?.startsWith('https://') ?? false ? image : null,
      handle: video ? 'SkillSwap video call' : 'SkillSwap voice call',
      type: video ? 1 : 0,
      duration: Call.ringTime.inMilliseconds,
      // SkillSwap shows its own missed-call notification and call screen.
      missedCallNotification: const NotificationParams(showNotification: false),
      callingNotification: const NotificationParams(showNotification: false),
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        isShowFullLockedScreen: true,
        isImportant: true,
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#0E1A1F',
        actionColor: '#277A70',
        textColor: '#F2F4F3',
        incomingCallNotificationChannelName: 'Incoming calls',
        missedCallNotificationChannelName: 'Missed calls',
        textAccept: 'Accept',
        textDecline: 'Decline',
      ),
    ),
  );

  /// Android 14 and later ask separately before a call may cover the lock
  /// screen.
  static Future<void> askToShowOverLock() async {
    if (!DeviceBridge.isAndroid) return;
    try {
      if (!await FlutterCallkitIncoming.canUseFullScreenIntent()) {
        await FlutterCallkitIncoming.requestFullIntentPermission();
      }
    } catch (error) {
      debugPrint('Full-screen calls not requested: $error');
    }
  }
}
