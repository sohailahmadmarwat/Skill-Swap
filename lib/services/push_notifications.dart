import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef AppRoute = ({String name, String? argument});

/// Where tapping a notification leads.
AppRoute? routeForNotification(Map<String, dynamic> data) {
  final requestId = data['requestId'];
  final id = requestId is String && requestId.isNotEmpty ? requestId : null;
  return switch (data['type']) {
    'request_answered' when id != null => (name: '/chat', argument: id),
    'request' || 'request_answered' => (name: '/swap-requests', argument: null),
    'message' || 'missed_call' when id != null => (name: '/chat', argument: id),
    'session' => (name: '/schedule', argument: null),
    // A ringing call opens by itself as soon as the app is running.
    _ => null,
  };
}

enum PushResult { on, denied, unavailable }

/// Push notifications for this device. The user switches them on; nothing is
/// requested at startup.
class PushNotifications extends ChangeNotifier {
  PushNotifications._();

  static final PushNotifications instance = PushNotifications._();

  static const _webKey = String.fromEnvironment('FCM_VAPID_KEY');
  static const _enabledKey = 'skillswap.push.enabled';
  static const _dismissedKey = 'skillswap.push.dismissed';

  bool _enabled = false;
  bool _dismissed = false;
  bool _ready = false;
  String? _token;
  StreamSubscription<String>? _refreshSubscription;

  bool get enabled => _enabled;

  bool get supported =>
      Firebase.apps.isNotEmpty &&
      (kIsWeb
          ? _webKey.isNotEmpty
          : defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS ||
                defaultTargetPlatform == TargetPlatform.macOS);

  bool get shouldSuggest => supported && _ready && !_enabled && !_dismissed;

  DocumentReference<Map<String, dynamic>>? _device(String token) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid == null
        ? null
        : FirebaseFirestore.instance.doc('users/$uid/devices/$token');
  }

  /// Called after sign-in: restores the saved choice and refreshes the token.
  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_enabledKey) ?? false;
      _dismissed = prefs.getBool(_dismissedKey) ?? false;
      if (_enabled && supported) {
        final settings = await FirebaseMessaging.instance
            .getNotificationSettings();
        // The user may have turned them off in the system settings.
        if (_allowed(settings)) {
          await _register();
        } else {
          _enabled = false;
        }
      }
    } catch (error) {
      debugPrint('Push notifications not refreshed: $error');
    }
    _ready = true;
    notifyListeners();
  }

  Future<PushResult> enable() async {
    if (!supported) return PushResult.unavailable;
    final settings = await FirebaseMessaging.instance.requestPermission();
    if (!_allowed(settings)) return PushResult.denied;
    await _register();
    _enabled = true;
    await _save(_enabledKey, true);
    return PushResult.on;
  }

  Future<void> disable() async {
    await unregisterDevice();
    _enabled = false;
    await _save(_enabledKey, false);
  }

  Future<void> dismissSuggestion() async {
    _dismissed = true;
    await _save(_dismissedKey, true);
  }

  /// Stops sending this account's notifications here. Used before sign-out,
  /// so the next person on the device does not receive them.
  Future<void> unregisterDevice() async {
    await _refreshSubscription?.cancel();
    _refreshSubscription = null;
    final token = _token;
    _token = null;
    if (token != null) await _device(token)?.delete();
  }

  bool _allowed(NotificationSettings settings) =>
      settings.authorizationStatus == AuthorizationStatus.authorized ||
      settings.authorizationStatus == AuthorizationStatus.provisional;

  Future<void> _register() async {
    final token = await FirebaseMessaging.instance.getToken(
      vapidKey: kIsWeb ? _webKey : null,
    );
    if (token == null) throw StateError('This device has no push token yet.');
    await _store(token);
    await _refreshSubscription?.cancel();
    _refreshSubscription = FirebaseMessaging.instance.onTokenRefresh.listen(
      (token) => unawaited(
        _store(token).catchError(
          (Object error) => debugPrint('New push token not saved: $error'),
        ),
      ),
    );
  }

  Future<void> _store(String token) async {
    final previous = _token;
    _token = token;
    if (previous != null && previous != token) {
      await _device(previous)?.delete();
    }
    await _device(token)?.set({
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _save(String key, bool value) async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }
}
