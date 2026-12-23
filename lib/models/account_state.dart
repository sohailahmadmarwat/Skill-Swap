import 'package:cloud_firestore/cloud_firestore.dart';

/// What this student has read, cleared or deleted for themselves only. It is
/// kept in their private `users/{uid}` record, so it follows them to every
/// device and the other student is never affected.
class AccountState {
  const AccountState({
    this.seenAt,
    this.clearedAt,
    this.isClearing = false,
    this.dismissed = const {},
    this.clearedChats = const {},
  });

  /// When the notification list was last opened.
  final DateTime? seenAt;

  /// Notifications up to this moment were removed with "Clear all".
  final DateTime? clearedAt;

  /// "Clear all" was just tapped and the server has not set the time yet.
  final bool isClearing;

  /// Notifications removed one by one, by sliding them away.
  final Set<String> dismissed;

  /// Deleted chats by request ID. Messages up to that moment stay hidden. The
  /// time is null until the server has set it.
  final Map<String, DateTime?> clearedChats;

  factory AccountState.fromFirestore(Map<String, dynamic> data) {
    DateTime? time(Object? value) =>
        value is Timestamp ? value.toDate().toUtc() : null;
    final dismissed = data['dismissedNotifications'];
    final chats = data['clearedChats'];
    return AccountState(
      seenAt: time(data['notificationsSeenAt']),
      clearedAt: time(data['notificationsClearedAt']),
      isClearing:
          data.containsKey('notificationsClearedAt') &&
          data['notificationsClearedAt'] == null,
      dismissed: {
        if (dismissed is List)
          for (final id in dismissed) '$id',
      },
      clearedChats: {
        if (chats is Map)
          for (final MapEntry(:key, :value) in chats.entries)
            '$key': time(value),
      },
    );
  }
}
