import 'dart:async';

import 'package:flutter/widgets.dart';

import 'cloud_firestore_services.dart';

/// Whether a student has the app open, and when they last did.
typedef PresenceValue = ({bool online, DateTime lastSeen});

/// Tells connected students when this one is using the app.
class Presence with WidgetsBindingObserver {
  Presence._();

  static final Presence instance = Presence._();

  /// How often an open app repeats that it is online. Someone whose app was
  /// killed counts as offline soon after that.
  static const heartbeat = Duration(minutes: 3);

  Timer? _timer;
  bool _active = false;

  void start() {
    if (_active) return;
    _active = true;
    WidgetsBinding.instance.addObserver(this);
    _goOnline();
  }

  /// Must run before signing out, while writing is still allowed.
  Future<void> stop() async {
    if (!_active) return;
    _active = false;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    await _save(online: false);
  }

  static bool isOnline(PresenceValue? value) =>
      value != null &&
      value.online &&
      DateTime.now().difference(value.lastSeen) <
          heartbeat + const Duration(minutes: 1);

  void _goOnline() {
    _timer?.cancel();
    _timer = Timer.periodic(heartbeat, (_) => unawaited(_save(online: true)));
    unawaited(_save(online: true));
  }

  Future<void> _save({required bool online}) async {
    try {
      await CloudFirestoreService().setPresence(online: online);
    } catch (error) {
      debugPrint('Last seen not updated: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _goOnline();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _timer?.cancel();
      unawaited(_save(online: false));
    }
  }
}
