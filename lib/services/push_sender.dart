import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/firebase_emulators.dart';

/// Tells the push service (see push/) what just happened, so it can notify the
/// other student while their app is closed. The service checks the event in
/// Firestore and decides the wording and the receiver itself.
abstract final class PushSender {
  static const _fixedUrl = String.fromEnvironment('PUSH_URL');

  /// Says where the push service is. It lies on the website, so the service can
  /// be added or moved without a new version of the app.
  static const _settings = 'https://skill-swap-89bf0.web.app/push.json';

  static Uri? _address;
  static bool _looked = false;

  /// Never waits and never fails: the action itself already succeeded.
  static void report(String type, String id) {
    if (useFirebaseEmulators) return;
    unawaited(_send(type, id));
  }

  static Future<Uri?> _findAddress() async {
    if (_looked) return _address;
    var url = _fixedUrl;
    if (url.isEmpty) {
      final response = await http
          .get(Uri.parse(_settings))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final settings = jsonDecode(response.body);
      url = settings is Map ? '${settings['url'] ?? ''}' : '';
    }
    _looked = true;
    final address = Uri.tryParse(url);
    return _address = address?.scheme == 'https' ? address : null;
  }

  static Future<void> _send(String type, String id) async {
    try {
      final address = await _findAddress();
      if (address == null) return;
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token == null) return;
      final response = await http
          .post(
            address,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'type': type,
              'id': id,
              'offset': DateTime.now().timeZoneOffset.inMinutes,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        debugPrint('Push service answered ${response.statusCode}');
      }
    } catch (error) {
      debugPrint('Push not sent: $error');
    }
  }
}
