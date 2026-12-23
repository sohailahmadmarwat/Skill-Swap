import 'dart:async';

import 'package:flutter/material.dart';

import '../models/student.dart';
import '../services/app_activity.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../utils/dates.dart';
import '../utils/friendly_errors.dart';
import '../widgets/confirm_dialog.dart';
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

  void _snack(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  /// Runs after a row was slid away.
  Future<void> _dismiss(AppNotification item) async {
    _activity.dismissNotification(item.id);
    _snack(
      'Notification cleared.',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => unawaited(_restore(item)),
      ),
    );
    try {
      await _service.dismissNotification(item.id);
    } catch (error) {
      // The slid-away row must be gone before the same one can come back.
      await WidgetsBinding.instance.endOfFrame;
      _activity.restoreNotification(item.id);
      _snack(friendlyError(error, action: 'clear the notification'));
    }
  }

  Future<void> _restore(AppNotification item) async {
    _activity.restoreNotification(item.id);
    try {
      await _service.restoreNotification(item.id);
    } catch (error) {
      _activity.dismissNotification(item.id);
      _snack(friendlyError(error, action: 'bring the notification back'));
    }
  }

  Future<void> _clearAll() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Clear all notifications?',
      message:
          'This empties the list. Your requests, sessions and messages are '
          'not deleted.',
      confirmLabel: 'Clear all',
      cancelLabel: 'Cancel',
      icon: Icons.clear_all_rounded,
    );
    if (!confirmed || !mounted) return;
    final before = _activity.notificationsClearedAt;
    _activity.clearNotifications();
    _snack('All notifications cleared.');
    try {
      await _service.clearNotifications();
    } catch (error) {
      _activity.restoreNotifications(before);
      _snack(friendlyError(error, action: 'clear the notifications'));
    }
  }

  Future<Student?> _profile(String uid) => _profiles[uid] ??= _service
      .getPublicProfile(uid)
      .catchError((Object error) {
        debugPrint('Notification shown without a name: $error');
        return null;
      });

  /// Draws the page: title, "Clear all" and the list.
  @override
  Widget build(BuildContext context) => Scaffold(
    // Top bar
    appBar: AppBar(
      title: const Text('Notifications'),
      actions: [
        // "Clear all" button, only while there is something to clear
        ListenableBuilder(
          listenable: _activity,
          builder: (context, _) => _activity.notifications.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  key: const ValueKey('clearNotificationsButton'),
                  tooltip: 'Clear all notifications',
                  icon: Icon(
                    Icons.clear_all_rounded,
                    color: AppColors.textPrimary,
                  ),
                  onPressed: _clearAll,
                ),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: _activity,
      builder: (context, _) {
        final items = _activity.notifications;
        if (items.isEmpty) {
          // Empty list: bell icon and text
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Icon
                Icon(
                  Icons.notifications_none_rounded,
                  color: AppColors.textSecondary,
                  size: 44,
                ),
                const SizedBox(height: 12),
                // Text
                Text(
                  'No notifications yet',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ),
          );
        }
        // The list with a thin line between the rows
        return ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: items.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: 76),
          // Slide a row left or right to clear it.
          itemBuilder: (context, index) => Dismissible(
            key: ValueKey('notification-${items[index].id}'),
            background: _clearBackground(Alignment.centerLeft),
            secondaryBackground: _clearBackground(Alignment.centerRight),
            onDismissed: (_) => unawaited(_dismiss(items[index])),
            child: _row(items[index]),
          ),
        );
      },
    ),
  );

  /// The red area with a bin that shows behind a row while it slides.
  Widget _clearBackground(Alignment side) => Container(
    color: AppColors.danger,
    alignment: side,
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: const Icon(Icons.delete_outline_rounded, color: AppColors.onPrimary),
  );

  /// One notification: photo, text and time. Tapping it opens its screen.
  Widget _row(AppNotification item) {
    final seen = _seenBefore;
    final isNew = seen == null || item.time.isAfter(seen);
    // Loads the name and photo of the student
    return FutureBuilder<Student?>(
      key: ValueKey(item.id),
      future: _profile(item.otherUid),
      builder: (context, snapshot) {
        final name = snapshot.data?.name ?? 'A student';
        // The row
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 6,
          ),
          // Photo
          leading: UserAvatar(name: name, image: snapshot.data?.image),
          // What happened; bold when new
          title: Text(
            item.text(name),
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14.5,
              fontWeight: isNew ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
          // When it happened
          subtitle: Text(
            [if (isNew) 'New', ?item.detail, listTime(item.time)].join(' · '),
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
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
