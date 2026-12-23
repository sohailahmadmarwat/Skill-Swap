import 'package:flutter/material.dart';

import '../services/incoming_calls.dart';
import '../services/push_notifications.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';

/// Switches notifications and explains the result.
Future<void> setNotifications(
  BuildContext context, {
  required bool enabled,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  String message;
  try {
    if (enabled) {
      message = switch (await PushNotifications.instance.enable()) {
        PushResult.on => 'Notifications are on for this device.',
        PushResult.denied =>
          'Notifications are blocked. Allow them for SkillSwap in your device '
              'or browser settings, then try again.',
        PushResult.unavailable =>
          'Notifications are not available on this device.',
      };
      if (PushNotifications.instance.enabled) {
        await IncomingCalls.askToShowOverLock();
      }
    } else {
      await PushNotifications.instance.disable();
      message = 'Notifications are off for this device.';
    }
  } catch (error) {
    message = friendlyError(error, action: 'change notifications');
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Explains the benefit before the system permission dialog appears.
class NotificationPrompt extends StatelessWidget {
  const NotificationPrompt({super.key});

  @override
  // Card on Home that offers notifications
  Widget build(BuildContext context) => Container(
    key: const ValueKey('notificationPrompt'),
    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    padding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
    decoration: AppColors.card(radius: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Bell icon and text
        Row(
          children: [
            Icon(Icons.notifications_active_outlined, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              // Text
              child: Text(
                'Know when someone replies, messages or calls you.',
                style: TextStyle(color: AppColors.textPrimary, height: 1.35),
              ),
            ),
          ],
        ),
        // The two buttons
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            // "Not now" button
            TextButton(
              onPressed: PushNotifications.instance.dismissSuggestion,
              child: const Text('Not now'),
            ),
            // "Turn on" button
            TextButton(
              onPressed: () => setNotifications(context, enabled: true),
              child: const Text('Turn on'),
            ),
          ],
        ),
      ],
    ),
  );
}
