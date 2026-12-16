import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/scheduled_session.dart';
import 'device_bridge.dart';

typedef SessionReminder = ({DateTime at, String title, String body});

/// Reminds both students before an accepted session. Android sets its own
/// alarms, so reminders appear with the app closed. Elsewhere they appear
/// while the app is open.
class SessionReminders extends ChangeNotifier {
  SessionReminders._();

  static final SessionReminders instance = SessionReminders._();

  static const leadTimes = [Duration(days: 1), Duration(minutes: 15)];
  static const _offKey = 'skillswap.reminders.off';
  static const _askedKey = 'skillswap.reminders.asked';
  static const _maxReminders = 40;

  /// Shows a reminder inside the open app.
  void Function(SessionReminder reminder)? onDue;

  bool _enabled = true;
  bool get enabled => _enabled;

  List<ScheduledSession> _sessions = const [];
  String? _uid;
  Future<String?> Function(String uid)? _nameOf;
  final Map<String, String> _names = {};
  final List<Timer> _timers = [];
  int _run = 0;

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = !(prefs.getBool(_offKey) ?? false);
      notifyListeners();
    } catch (error) {
      debugPrint('Reminder setting unavailable: $error');
    }
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_offKey, !value);
    await _apply();
  }

  /// Called whenever the user's sessions change, so cancelled and moved
  /// sessions lose their old reminders.
  Future<void> sync({
    required String uid,
    required List<ScheduledSession> sessions,
    required Future<String?> Function(String uid) nameOf,
  }) {
    _uid = uid;
    _sessions = sessions;
    _nameOf = nameOf;
    return _apply();
  }

  /// On sign-out, so the next person on the device gets no reminders.
  Future<void> clear() {
    _uid = null;
    _sessions = const [];
    _names.clear();
    return _apply();
  }

  Future<void> _apply() async {
    final run = ++_run;
    final now = DateTime.now();
    final uid = _uid;
    final upcoming = [
      if (_enabled && uid != null)
        for (final session in _sessions)
          if (session.status == ScheduledSessionStatus.accepted &&
              session.startsAt.isAfter(now))
            session,
    ];
    for (final session in upcoming) {
      final partner = partnerOf(session, uid!);
      if (_names.containsKey(partner)) continue;
      try {
        final name = await _nameOf!(partner);
        if (name != null) _names[partner] = name;
      } catch (error) {
        debugPrint('Reminder shown without a name: $error');
      }
    }
    // A newer change is already being applied.
    if (run != _run) return;

    final reminders = remindersFor(
      upcoming,
      now: now,
      partnerName: (session) =>
          _names[partnerOf(session, uid!)] ?? 'your swap partner',
    );
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    try {
      if (DeviceBridge.isAndroid) {
        await DeviceBridge.setReminders(
          jsonEncode([
            for (final item in reminders)
              {
                'at': item.at.millisecondsSinceEpoch,
                'title': item.title,
                'body': item.body,
              },
          ]),
        );
        if (reminders.isNotEmpty) await _askOnce();
      } else {
        for (final item in reminders) {
          final wait = item.at.difference(DateTime.now());
          // Browsers cannot wait longer than 24 days.
          if (wait > const Duration(days: 20)) continue;
          _timers.add(Timer(wait, () => onDue?.call(item)));
        }
      }
    } catch (error) {
      debugPrint('Session reminders not set: $error');
    }
  }

  /// Android asks for permission to show notifications. Asked when the first
  /// session is agreed, because that is when the reason is clear.
  Future<void> _askOnce() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_askedKey) ?? false) return;
    await prefs.setBool(_askedKey, true);
    await FirebaseMessaging.instance.requestPermission();
  }

  static String partnerOf(ScheduledSession session, String uid) => session
      .participantUids
      .firstWhere((item) => item != uid, orElse: () => uid);

  /// The reminders that are still ahead, soonest first.
  static List<SessionReminder> remindersFor(
    List<ScheduledSession> sessions, {
    required DateTime now,
    required String Function(ScheduledSession session) partnerName,
  }) {
    final reminders = <SessionReminder>[];
    for (final session in sessions) {
      if (session.status != ScheduledSessionStatus.accepted) continue;
      final local = session.startsAt.toLocal();
      final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
      final minute = local.minute.toString().padLeft(2, '0');
      final time = '$hour:$minute ${local.hour < 12 ? 'AM' : 'PM'}';
      for (final lead in leadTimes) {
        final at = session.startsAt.subtract(lead);
        if (!at.isAfter(now)) continue;
        final when = lead.inDays > 0
            ? 'is tomorrow'
            : 'starts in ${lead.inMinutes} minutes';
        reminders.add((
          at: at,
          title: 'Your session with ${partnerName(session)} $when',
          body:
              'At $time, for ${session.durationMinutes} minutes. '
              'Tap to see your sessions.',
        ));
      }
    }
    reminders.sort((first, second) => first.at.compareTo(second.at));
    return reminders.take(_maxReminders).toList();
  }
}
