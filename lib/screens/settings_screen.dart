import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/firebase_auth_service.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';

/// Settings: change the email address or the password of the account.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.authService});

  /// Replaced in tests.
  final FirebaseAuthService? authService;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final FirebaseAuthService _auth =
      widget.authService ?? FirebaseAuthService();

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(duration: const Duration(seconds: 7), content: Text(text)),
      );
  }

  Future<void> _changeEmail() async {
    final newEmail = await showDialog<String>(
      context: context,
      builder: (_) => _ChangeEmailDialog(auth: _auth),
    );
    if (newEmail == null || !mounted) return;
    _showMessage(
      'We sent a link to $newEmail. Open it to finish the change, then sign '
      'in with the new email. Until then your old email still works.',
    );
  }

  Future<void> _changePassword() async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _ChangePasswordDialog(auth: _auth),
    );
    if (changed != true || !mounted) return;
    _showMessage('Your password has been changed.');
  }

  /// Draws the page: a heading and the two rows.
  @override
  Widget build(BuildContext context) => Scaffold(
    // Top bar
    appBar: AppBar(title: const Text('Settings')),
    // The rows, one below the other
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        // Section title
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Semantics(
            header: true,
            child: Text(
              'Sign-in details',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        if (_auth.usesPassword) ...[
          // Row: change email. Shows the current address below the title.
          _row(
            key: const ValueKey('changeEmailRow'),
            icon: Icons.alternate_email_rounded,
            title: 'Change email',
            subtitle: _auth.currentEmail ?? 'No email address',
            onTap: _changeEmail,
          ),
          // Row: change password.
          _row(
            key: const ValueKey('changePasswordRow'),
            icon: Icons.lock_outline_rounded,
            title: 'Change password',
            subtitle: 'You need your current password',
            onTap: _changePassword,
          ),
        ] else
          // Google accounts have no SkillSwap password to change.
          Card(
            key: const ValueKey('googleAccountNote'),
            margin: EdgeInsets.zero,
            // Space around the text
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'You sign in with Google'
                '${_auth.currentEmail == null ? '' : ' as ${_auth.currentEmail}'}'
                '. Your email and password belong to your Google account, so '
                'change them in your Google account settings.',
                style: TextStyle(color: AppColors.textSecondary, height: 1.45),
              ),
            ),
          ),
      ],
    ),
  );

  /// One tappable settings row: icon, title, small text and an arrow.
  Widget _row({
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      // The row
      child: ListTile(
        key: key,
        leading: Icon(icon, color: AppColors.primary),
        title: Text(title, style: TextStyle(color: AppColors.textPrimary)),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        trailing: Icon(Icons.chevron_right, color: AppColors.textSecondary),
        onTap: onTap,
      ),
    ),
  );
}

/// What went wrong, in words the student can act on.
String _accountError(Object error, {required String action}) {
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'wrong-password' ||
          'invalid-credential' ||
          'invalid-login-credentials':
        return 'Your current password is not correct.';
      case 'weak-password' || 'password-does-not-meet-requirements':
        return 'Choose a stronger new password.';
      case 'invalid-email' || 'invalid-new-email':
        return 'Enter a valid email address.';
      case 'email-already-in-use':
        return 'Another account already uses this email.';
      case 'too-many-requests':
        return 'Too many attempts. Wait a few minutes, then try again.';
      case 'network-request-failed':
        return 'Check your internet connection and try again.';
      case 'user-token-expired' || 'requires-recent-login':
        return 'Your sign-in has expired. Log out, sign in again, then retry.';
    }
  }
  return friendlyError(error, action: action);
}

/// A password box with an eye button that shows or hides the text.
class _PasswordField extends StatefulWidget {
  const _PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.errorText,
    this.isNew = false,
    this.enabled = true,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String? errorText;

  /// A new password, so password managers offer to save it.
  final bool isNew;
  final bool enabled;
  final VoidCallback? onSubmitted;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _hidden = true;

  /// The text box itself.
  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    enabled: widget.enabled,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: [
      widget.isNew ? AutofillHints.newPassword : AutofillHints.password,
    ],
    textInputAction: widget.onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    onSubmitted: widget.onSubmitted == null
        ? null
        : (_) => widget.onSubmitted!(),
    decoration: InputDecoration(
      labelText: widget.label,
      errorText: widget.errorText,
      errorMaxLines: 3,
      // Eye button: show or hide the password.
      suffixIcon: IconButton(
        tooltip: _hidden ? 'Show password' : 'Hide password',
        icon: Icon(_hidden ? Icons.visibility_off : Icons.visibility),
        onPressed: () => setState(() => _hidden = !_hidden),
      ),
    ),
  );
}

/// The frame both dialogs share: fields, one error line, Cancel and Save. It
/// stays open while saving, so a mistake can be corrected without retyping.
class _AccountDialog extends StatelessWidget {
  const _AccountDialog({
    required this.icon,
    required this.title,
    required this.intro,
    required this.fields,
    required this.saveLabel,
    required this.saving,
    required this.error,
    required this.onSave,
  });

  final IconData icon;
  final String title;
  final String intro;
  final List<Widget> fields;
  final String saveLabel;
  final bool saving;
  final String? error;
  final VoidCallback onSave;

  /// The pop-up: icon, title, fields and buttons.
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      icon: Icon(icon, color: AppColors.primary),
      title: Text(title),
      // Scrolls, so the keyboard never covers a field.
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Short explanation
            Text(intro),
            // The text fields of this dialog
            for (final field in fields) ...[const SizedBox(height: 14), field],
            // Error from Firebase, for example a wrong password
            if (error != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  key: const ValueKey('accountDialogError'),
                  style: TextStyle(color: AppColors.error, fontSize: 13),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        // Cancel button
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        // Save button; shows a small spinner while saving
        ElevatedButton(
          key: const ValueKey('accountDialogSave'),
          onPressed: saving ? null : onSave,
          child: saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    semanticsLabel: 'Saving',
                  ),
                )
              : Text(saveLabel),
        ),
      ],
    ),
  );
}

/// Asks for the new email and the password. Closes with the new address once
/// the confirmation link is on its way.
class _ChangeEmailDialog extends StatefulWidget {
  const _ChangeEmailDialog({required this.auth});

  final FirebaseAuthService auth;

  @override
  State<_ChangeEmailDialog> createState() => _ChangeEmailDialogState();
}

class _ChangeEmailDialogState extends State<_ChangeEmailDialog> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _saving = false;
  String? _emailError;
  String? _passwordError;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String? _checkEmail(String email) {
    if (email.isEmpty) return 'Enter your new email.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'Enter a valid email address.';
    }
    if (email.toLowerCase() == widget.auth.currentEmail?.toLowerCase()) {
      return 'This is already your email.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    final email = _email.text.trim();
    setState(() {
      _error = null;
      _emailError = _checkEmail(email);
      _passwordError = _password.text.isEmpty
          ? 'Enter your current password.'
          : null;
    });
    if (_emailError != null || _passwordError != null) return;
    setState(() => _saving = true);
    try {
      await widget.auth.changeEmail(password: _password.text, newEmail: email);
      if (mounted) Navigator.pop(context, email);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _accountError(error, action: 'change your email');
      });
    }
  }

  /// Fills the shared pop-up with the two email fields.
  @override
  Widget build(BuildContext context) => _AccountDialog(
    icon: Icons.alternate_email_rounded,
    title: 'Change email',
    intro: 'We will send a link to the new address to make sure it is yours.',
    saveLabel: 'Send link',
    saving: _saving,
    error: _error,
    onSave: _save,
    fields: [
      // New email address
      TextField(
        key: const ValueKey('newEmailField'),
        controller: _email,
        enabled: !_saving,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        autofillHints: const [AutofillHints.email],
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: 'New email',
          errorText: _emailError,
          errorMaxLines: 3,
        ),
      ),
      // Current password, to prove it is really the owner
      _PasswordField(
        key: const ValueKey('currentPasswordField'),
        controller: _password,
        label: 'Current password',
        errorText: _passwordError,
        enabled: !_saving,
        onSubmitted: _save,
      ),
    ],
  );
}

/// Asks for the current password and the new one twice. Closes with true once
/// the password is changed.
class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.auth});

  final FirebaseAuthService auth;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _repeat = TextEditingController();
  bool _saving = false;
  String? _currentError;
  String? _nextError;
  String? _repeatError;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _error = null;
      _currentError = _current.text.isEmpty
          ? 'Enter your current password.'
          : null;
      // The same rule as on the sign-up screen.
      _nextError = _next.text.length < 6
          ? 'Use at least 6 characters.'
          : _next.text == _current.text
          ? 'Choose a password you are not using now.'
          : null;
      _repeatError = _repeat.text == _next.text
          ? null
          : 'The two new passwords are not the same.';
    });
    if (_currentError != null || _nextError != null || _repeatError != null) {
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.auth.changePassword(
        currentPassword: _current.text,
        newPassword: _next.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _accountError(error, action: 'change your password');
      });
    }
  }

  /// Fills the shared pop-up with the three password fields.
  @override
  Widget build(BuildContext context) => _AccountDialog(
    icon: Icons.lock_outline_rounded,
    title: 'Change password',
    intro: 'Your other devices will have to sign in again.',
    saveLabel: 'Change',
    saving: _saving,
    error: _error,
    onSave: _save,
    fields: [
      // Current password
      _PasswordField(
        key: const ValueKey('currentPasswordField'),
        controller: _current,
        label: 'Current password',
        errorText: _currentError,
        enabled: !_saving,
      ),
      // New password
      _PasswordField(
        key: const ValueKey('newPasswordField'),
        controller: _next,
        label: 'New password (6+ characters)',
        errorText: _nextError,
        isNew: true,
        enabled: !_saving,
      ),
      // New password again, to catch typing mistakes
      _PasswordField(
        key: const ValueKey('repeatPasswordField'),
        controller: _repeat,
        label: 'Repeat new password',
        errorText: _repeatError,
        isNew: true,
        enabled: !_saving,
        onSubmitted: _save,
      ),
    ],
  );
}
