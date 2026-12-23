import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/student.dart';
import '../models/user_session.dart';
import '../services/firebase_auth_service.dart';
import '../theme/colors.dart';
import '../widgets/page_frame.dart';

/// Shown after sign-up until the link in the email has been opened.
class EmailVerificationScreen extends StatefulWidget {
  const EmailVerificationScreen({
    super.key,
    this.department,
    this.initialMessage,
  });

  final String? department;
  final String? initialMessage;

  @override
  State<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen> {
  final FirebaseAuthService _authService = FirebaseAuthService();
  Timer? _cooldownTimer;
  bool _isChecking = false;
  bool _isSending = false;
  String? _message;
  bool _messageIsError = false;
  int _cooldownSeconds = 0;

  User? get _user => _authService.currentUser;

  @override
  void initState() {
    super.initState();
    _message = widget.initialMessage;
    _updateCooldown();
    _cooldownTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _updateCooldown(),
    );
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _updateCooldown() {
    if (!mounted) return;
    final duration = _authService.verificationCooldownRemaining();
    final seconds =
        duration.inSeconds + (duration.inMilliseconds % 1000 == 0 ? 0 : 1);
    if (seconds != _cooldownSeconds) {
      setState(() => _cooldownSeconds = seconds);
    }
  }

  void _setMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageIsError = isError;
    });
  }

  Future<void> _resend() async {
    if (_isSending || _cooldownSeconds > 0) return;
    setState(() => _isSending = true);
    try {
      await _authService.sendVerificationEmail();
      _setMessage('Verification email sent. Check your inbox and spam folder.');
      _updateCooldown();
    } on VerificationCooldownException catch (error) {
      _updateCooldown();
      _setMessage(
        'Please wait ${error.remaining.inSeconds + 1} seconds before requesting another email.',
      );
    } on FirebaseAuthException catch (error) {
      if (error.code == 'too-many-requests') {
        _setMessage(
          'Too many requests. Please wait a little while before trying again.',
          isError: true,
        );
      } else {
        _setMessage(
          'We could not send the email. Check your connection and try again.',
          isError: true,
        );
      }
    } on StateError catch (error) {
      _setMessage(error.message.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _checkVerification() async {
    if (_isChecking) return;
    setState(() => _isChecking = true);
    try {
      final profile = await _authService.refreshVerificationAndLoadProfile(
        department: widget.department,
      );
      if (!mounted) return;
      if (profile == null) {
        _setMessage(
          'Your email is not verified yet. Open the link in your email, then check again.',
        );
        return;
      }
      _activateProfile(profile);
      Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
    } on FirebaseAuthException catch (error) {
      _setMessage(
        error.code == 'too-many-requests'
            ? 'Too many requests. Please wait a little while and try again.'
            : 'We could not refresh your account. Check your connection and try again.',
        isError: true,
      );
    } on FirebaseException catch (error) {
      _setMessage(
        error.code == 'permission-denied'
            ? 'Your account was verified, but profile access was denied. Please try again shortly.'
            : 'We could not finish setting up your profile. Check your connection and try again.',
        isError: true,
      );
    } on FormatException catch (error) {
      _setMessage(error.message, isError: true);
    } on StateError catch (error) {
      _setMessage(error.message.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  void _activateProfile(Student profile) {
    final uid = profile.id;
    if (uid == null) throw StateError('The loaded profile has no user ID.');
    UserSession.setAuthenticatedUser(uid: uid, profile: profile);
  }

  Future<void> _signOut() async {
    await _authService.signOut();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    final email = _user?.email ?? 'your email address';
    // The whole page
    return Scaffold(
      // Top bar
      appBar: AppBar(
        title: const Text('Verify your email'),
        // Sign out icon in the top left
        leading: IconButton(
          tooltip: 'Sign out',
          icon: const Icon(Icons.logout),
          onPressed: _signOut,
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PageFrame.margin),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: PageFrame.maxWidth),
              // Card in the middle of the page
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Email icon
                    Icon(
                      Icons.mark_email_unread_outlined,
                      color: AppColors.primary,
                      size: 56,
                    ),
                    const SizedBox(height: 20),
                    // Heading
                    Text(
                      'Check your inbox',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Instructions with the email address
                    Text(
                      'Verify $email to set up your profile and continue. Check your inbox, or request a new verification email below.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    if (_message != null) ...[
                      const SizedBox(height: 18),
                      // Result of the last action, red for a problem
                      Text(
                        _message!,
                        key: const ValueKey('verificationMessage'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _messageIsError
                              ? AppColors.error
                              : AppColors.accent,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    // "I have verified my email" button, full width
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        key: const ValueKey('checkVerificationButton'),
                        onPressed: _isChecking ? null : _checkVerification,
                        // Spinner while checking
                        icon: _isChecking
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh),
                        // Button text
                        label: Text(
                          _isChecking
                              ? 'Checking...'
                              : 'I have verified my email',
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    // "Resend verification email" button; it waits 60 seconds
                    // between emails
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('resendVerificationButton'),
                        onPressed: _isSending || _cooldownSeconds > 0
                            ? null
                            : _resend,
                        icon: const Icon(Icons.send_outlined),
                        // Button text, with the seconds left
                        label: Text(
                          _isSending
                              ? 'Sending...'
                              : _cooldownSeconds > 0
                              ? 'Resend available in ${_cooldownSeconds}s'
                              : 'Resend verification email',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
