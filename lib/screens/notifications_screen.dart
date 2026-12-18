import 'dart:async';

import 'package:flutter/material.dart';

import '../models/student.dart';
import '../services/app_activity.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../utils/dates.dart';
import '../widgets/user_avatar.dart';

/// Everything behind the bell. Opening it clears the count.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.firestoreService});

  final CloudFirestoreService? firestoreService;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final AppActivity _activity = AppActivity.instance;
  late final CloudFirestoreService _service =
      widget.firestoreService ?? CloudFirestoreService();
  final Map<String, Future<Student?>> _profiles = {};

  /// Kept from before opening, so what is new can still be marked.
  DateTime? _seenBefore;

  @override
  void initState() {
    super.initState();
    _seenBefore = _activity.notificationsSeenAt;
    _activity.addListener(_markSeen);
    _markSeen();
  }

  @override
  void dispose() {
    _activity.removeListener(_markSeen);
    super.dispose();
  }

  bool _saving = false;

  void _markSeen() {
    if (_saving || _activity.unreadNotifications == 0) return;
    _saving = true;
    unawaited(() async {
      try {
        await _service.markNotificationsSeen();
      } catch (error) {
        debugPrint('Notifications not marked as seen: $error');
      }
      _saving = false;
    }());
  }

  Future<Student?> _profile(String uid) => _profiles[uid] ??= _service
      .getPublicProfile(uid)
      .catchError((Object error) {
        debugPrint('Notification shown without a name: $error');
        return null;
      });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifications')),
    body: ListenableBuilder(
      listenable: _activity,
      builder: (context, _) {
        final items = _activity.notifications;
        if (items.isEmpty) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.notifications_none_rounded,
                  color: AppColors.textSecondary,
                  size: 44,
                ),
                SizedBox(height: 12),
                Text(
                  'No notifications yet',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: items.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: 76),
          itemBuilder: (context, index) => _row(items[index]),
        );
      },
    ),
  );

  Widget _row(AppNotification item) {
    final seen = _seenBefore;
    final isNew = seen == null || item.time.isAfter(seen);
    return FutureBuilder<Student?>(
      key: ValueKey(item.id),
      future: _profile(item.otherUid),
      builder: (context, snapshot) {
        final name = snapshot.data?.name ?? 'A student';
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 6,
          ),
          leading: UserAvatar(name: name, image: snapshot.data?.image),
          title: Text(
            item.text(name),
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14.5,
              fontWeight: isNew ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
          subtitle: Text(
            [if (isNew) 'New', ?item.detail, listTime(item.time)].join(' · '),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12.5,
            ),
          ),
          trailing: Icon(item.icon, color: AppColors.primary, size: 22),
          onTap: () => Navigator.pushNamed(
            context,
            item.route.name,
            arguments: item.route.argument,
          ),
        );
      },
    );
  }
}
