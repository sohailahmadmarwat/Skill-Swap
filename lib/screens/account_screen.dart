import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/student.dart';
import '../services/cloud_firestore_services.dart';
import '../services/device_bridge.dart';
import '../services/firebase_auth_service.dart';
import '../services/push_notifications.dart';
import '../services/session_reminders.dart';
import '../services/user_preferences.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';
import '../widgets/notification_prompt.dart';
import '../widgets/safety_actions.dart';

/// Account & Privacy: legal pages, blocked students and account deletion.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, this.authService, this.firestoreService});

  final FirebaseAuthService? authService;
  final CloudFirestoreService? firestoreService;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  late final FirebaseAuthService _auth =
      widget.authService ?? FirebaseAuthService();
  late final CloudFirestoreService _firestore =
      widget.firestoreService ?? CloudFirestoreService();
  final UserPreferences _prefs = UserPreferences.instance;
  final Map<String, Future<Student?>> _profiles = {};
  final PushNotifications _push = PushNotifications.instance;
  final SessionReminders _reminders = SessionReminders.instance;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _prefs.addListener(_onPreferencesChanged);
    _push.addListener(_onPreferencesChanged);
    _reminders.addListener(_onPreferencesChanged);
    unawaited(_prefs.ensureLoaded());
  }

  @override
  void dispose() {
    _prefs.removeListener(_onPreferencesChanged);
    _push.removeListener(_onPreferencesChanged);
    _reminders.removeListener(_onPreferencesChanged);
    super.dispose();
  }

  void _onPreferencesChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _deleteAccount() async {
    final usesPassword = _auth.usesPassword;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _DeleteAccountDialog(usesPassword: usesPassword),
    );
    if (password == null || !mounted) return;
    setState(() => _deleting = true);
    try {
      await _auth.deleteAccount(password: usesPassword ? password : null);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Your account has been deleted.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      final wrongPassword =
          error is FirebaseAuthException &&
          const {
            'wrong-password',
            'invalid-credential',
            'invalid-login-credentials',
          }.contains(error.code);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            wrongPassword
                ? 'That password is not correct. Nothing was deleted.'
                : '${friendlyError(error, action: 'delete your account')} '
                      'Your sign-in still exists, so you can retry.',
          ),
        ),
      );
    }
  }

  /// A section heading, for example "Blocked students".
  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
  );

  /// A row that opens a legal page.
  Widget _legalRow(String title, String route, IconData icon) => ListTile(
    leading: Icon(icon, color: AppColors.primary),
    title: Text(title, style: TextStyle(color: AppColors.textPrimary)),
    trailing: Icon(Icons.chevron_right, color: AppColors.textSecondary),
    onTap: () => Navigator.pushNamed(context, route),
  );

  /// One blocked student with an "Unblock" button.
  Widget _blockedRow(String uid) => FutureBuilder<Student?>(
    future: _profiles.putIfAbsent(uid, () => _firestore.getPublicProfile(uid)),
    builder: (context, snapshot) {
      final student =
          snapshot.data ??
          Student(
            id: uid,
            name: 'Student',
            department: '',
            teaches: '',
            wants: '',
            rating: 0,
          );
      // The row
      return ListTile(
        leading: Icon(Icons.block_rounded, color: AppColors.error),
        // Name
        title: Text(
          student.name,
          style: TextStyle(color: AppColors.textPrimary),
        ),
        // "Unblock" button
        trailing: TextButton(
          key: ValueKey('unblock-$uid'),
          onPressed: () => SafetyActions.unblock(this.context, student),
          child: const Text('Unblock'),
        ),
      );
    },
  );

  /// Draws the page. Going back is blocked while the account is deleted.
  @override
  Widget build(BuildContext context) {
    final blocked = _prefs.blockedUids;
    return PopScope(
      canPop: !_deleting,
      child: Scaffold(
        // Top bar
        appBar: AppBar(title: const Text('Account & Privacy')),
        body: _deleting
            // While deleting: loading circle and text
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: AppColors.accent),
                    const SizedBox(height: 16),
                    const Text('Deleting your account... Keep the app open.'),
                  ],
                ),
              )
            : Material(
                color: Colors.transparent,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  children: [
                    _heading('Notifications'),
                    // Switch: notifications on this device
                    SwitchListTile(
                      key: const ValueKey('notificationsSwitch'),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: const Text('Notify me on this device'),
                      subtitle: Text(
                        _push.supported
                            ? 'Requests, replies, messages, sessions and calls'
                            : 'Not available on this device or browser',
                      ),
                      value: _push.enabled,
                      onChanged: _push.supported
                          ? (on) => setNotifications(context, enabled: on)
                          : null,
                    ),
                    // Switch: session reminders
                    SwitchListTile(
                      key: const ValueKey('remindersSwitch'),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: const Text('Session reminders'),
                      subtitle: Text(
                        DeviceBridge.isAndroid
                            ? '1 day and 15 minutes before each session'
                            : '1 day and 15 minutes before each session, while '
                                  'SkillSwap is open',
                      ),
                      value: _reminders.enabled,
                      onChanged: _reminders.setEnabled,
                    ),
                    _heading('Legal'),
                    _legalRow(
                      'Privacy Policy',
                      '/privacy',
                      Icons.privacy_tip_outlined,
                    ),
                    _legalRow(
                      'Terms of Use',
                      '/terms',
                      Icons.description_outlined,
                    ),
                    _heading('Blocked students'),
                    if (blocked.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        // Text when nobody is blocked
                        child: Text(
                          'You have not blocked anyone.',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      )
                    else
                      for (final uid in blocked) _blockedRow(uid),
                    _heading('Delete account'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      // What deleting the account removes
                      child: Text(
                        'Permanently removes your sign-in, profile and photos, '
                        'and closes your pending requests and upcoming '
                        'sessions.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // "Delete account" button
                    OutlinedButton.icon(
                      key: const ValueKey('deleteAccountButton'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: BorderSide(color: AppColors.error),
                      ),
                      onPressed: _deleteAccount,
                      icon: const Icon(Icons.delete_forever_outlined),
                      label: const Text('Delete account'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Returns the typed password, or an empty string for Google accounts; null
/// when cancelled.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.usesPassword});

  final bool usesPassword;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _confirm() {
    if (widget.usesPassword && _password.text.isEmpty) {
      setState(() => _error = 'Enter your password to continue.');
      return;
    }
    Navigator.pop(context, _password.text);
  }

  /// The pop-up: warning, password and two buttons.
  @override
  Widget build(BuildContext context) => AlertDialog(
    // Warning icon
    icon: Icon(
      Icons.warning_amber_rounded,
      color: AppColors.error,
      semanticLabel: 'Warning',
    ),
    title: const Text('Delete your account?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Warning text
          Text(
            widget.usesPassword
                ? 'This cannot be undone. Enter your password to confirm.'
                : 'This cannot be undone. Google will ask you to sign in '
                      'again to confirm.',
          ),
          if (widget.usesPassword) ...[
            const SizedBox(height: 14),
            // Password, only for email accounts
            TextField(
              key: const ValueKey('deleteAccountPassword'),
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Password',
                errorText: _error,
              ),
              onSubmitted: (_) => _confirm(),
            ),
          ],
        ],
      ),
    ),
    actions: [
      // "Keep account" closes the pop-up
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Keep account'),
      ),
      // "Delete account" confirms
      ElevatedButton(
        key: const ValueKey('confirmDeleteAccount'),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.danger,
          foregroundColor: AppColors.onPrimary,
        ),
        onPressed: _confirm,
        child: const Text('Delete account'),
      ),
    ],
  );
}
