import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android features with no Flutter equivalent. The other end is
/// MainActivity.kt.
class DeviceBridge {
  const DeviceBridge._();

  static const _channel = MethodChannel('skillswap/device');

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Replaces every reminder alarm. [json] is a list of {at, title, body}.
  static Future<void> setReminders(String json) =>
      _channel.invokeMethod('setReminders', json);

  /// Calls [open] when a session reminder is tapped, also when it started the
  /// app.
  static Future<void> onReminderTapped(void Function() open) async {
    if (!isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openSchedule') open();
    });
    if (await _channel.invokeMethod<bool>('takeOpenSchedule') ?? false) open();
  }

  /// Shows the notification Android requires while the screen is shared.
  static Future<void> startScreenShare() =>
      _channel.invokeMethod('startScreenShare');

  static Future<void> stopScreenShare() =>
      _channel.invokeMethod('stopScreenShare');
}
