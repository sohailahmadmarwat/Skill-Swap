import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/user_session.dart';
import '../screens/email_verification_screen.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import 'page_frame.dart';

enum _AccessState {
  verified,
  suspended,
  unverified,
  signedOut,
  googleUnverified,
  error,
}

/// Protects every signed-in screen.
///
/// Someone already verified on this device sees the screen at once, and the
/// online check happens behind it. Firestore rules refuse a suspended account
/// on their own, so waiting here would only make navigation slow.
class VerifiedUserGate extends StatefulWidget {
  const VerifiedUserGate({super.key, required this.child});

  final Widget child;

  @override
  State<VerifiedUserGate> createState() => _VerifiedUserGateState();
}

class _VerifiedUserGateState extends State<VerifiedUserGate> {
  static const _recheckAfter = Duration(minutes: 5);
  static String? _checkedUid;
  static DateTime? _checkedAt;

  /// Shared, so screens further down the stack close as well.
  static final _blocked = ValueNotifier<(String, _AccessState, String?)?>(null);

  Future<_AccessState>? _accessFuture;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final user = Firebase.apps.isEmpty
        ? null
        : FirebaseAuth.instance.currentUser;
    if (user == null || !user.emailVerified) {
      _accessFuture = _checkAccess();
      return;
    }
    final checkedAt = _checkedAt;
    if (_checkedUid != user.uid ||
        checkedAt == null ||
        DateTime.now().difference(checkedAt) > _recheckAfter) {
      unawaited(_recheck(user.uid));
    }
  }

  Future<void> _recheck(String uid) async {
    _checkedUid = uid;
    _checkedAt = DateTime.now();
    final state = await _checkAccess();
    if (state == _AccessState.error) {
      // A slow or missing connection must not lock anyone out.
      _checkedAt = null;
    } else if (state == _AccessState.verified) {
      if (_blocked.value?.$1 == uid) _blocked.value = null;
    } else {
      _blocked.value = (uid, state, _suspensionReason);
    }
  }

  String? _suspensionReason;

  Future<_AccessState> _checkAccess() async {
    try {
      final auth = FirebaseAuth.instance;
      final user = auth.currentUser;
      if (user == null) return _AccessState.signedOut;
      final wasVerified = user.emailVerified;
      await user.reload();
      final refreshedUser = auth.currentUser;
      if (refreshedUser == null) return _AccessState.signedOut;
      if (refreshedUser.emailVerified) {
        // The rules read "verified" from the token, so it must be newer than
        // the verification itself.
        if (!wasVerified) await refreshedUser.getIdToken(true);
        final suspension = await CloudFirestoreService()
            .getCurrentUserSuspension();
        if (suspension != null) {
          _suspensionReason = suspension.reason;
          return _AccessState.suspended;
        }
        return _AccessState.verified;
      }
      if (refreshedUser.providerData.any(
        (provider) => provider.providerId == GoogleAuthProvider.PROVIDER_ID,
      )) {
        await auth.signOut();
        UserSession.clear();
        return _AccessState.googleUnverified;
      }
      return _AccessState.unverified;
    } on FirebaseException catch (error) {
      if (const {
        'user-disabled',
        'user-not-found',
        'user-token-expired',
      }.contains(error.code)) {
        return _AccessState.signedOut;
      }
      _errorMessage = error.code == 'network-request-failed'
          ? 'Check your connection and try again.'
          : 'We could not confirm your sign-in. Please try again.';
      return _AccessState.error;
    }
  }

  void _retry() {
    setState(() {
      _errorMessage = null;
      _accessFuture = _checkAccess();
    });
  }

  /// Shows the screen, or the reason why it is not allowed.
  @override
  Widget build(BuildContext context) => _accessFuture == null
      ? ValueListenableBuilder(
          valueListenable: _blocked,
          builder: (context, blocked, _) =>
              blocked == null ||
                  (FirebaseAuth.instance.currentUser?.uid ?? blocked.$1) !=
                      blocked.$1
              ? widget.child
              : _screenFor(blocked.$2, blocked.$3),
        )
      : _waitingForCheck();

  /// A loading circle until the check is done.
  Widget _waitingForCheck() => FutureBuilder<_AccessState>(
    future: _accessFuture,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return _screenFor(snapshot.data, _suspensionReason);
    },
  );

  /// Picks the page for each result of the check.
  Widget _screenFor(
    _AccessState? state,
    String? suspensionReason,
  ) => switch (state) {
    _AccessState.verified => widget.child,
    _AccessState.suspended => _SuspendedAccountScreen(
      reason:
          suspensionReason ??
          'Your account has been suspended by an administrator.',
    ),
    _AccessState.unverified => const EmailVerificationScreen(),
    _AccessState.signedOut => const _SignedOutMessage(),
    _AccessState.googleUnverified => const _SignedOutMessage(
      message:
          'This Google account is not verified. Verify it with Google, then sign in again.',
    ),
    _AccessState.error || null => _GateError(
      message: _errorMessage ?? 'Could not confirm your sign-in.',
      onRetry: _retry,
    ),
  };
}

/// Shown when nobody is signed in.
class _SignedOutMessage extends StatelessWidget {
  const _SignedOutMessage({
    this.message = 'Please sign in with a verified account to continue.',
  });

  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(PageFrame.margin),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: PageFrame.maxWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Text
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
              ),
              const SizedBox(height: 16),
              // "Go to sign in" button
              ElevatedButton(
                onPressed: () => Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/login',
                  (route) => false,
                ),
                child: const Text('Go to sign in'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Shown when the check failed, for example without internet.
class _GateError extends StatelessWidget {
  const _GateError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(PageFrame.margin),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: PageFrame.maxWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // What went wrong
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              // "Try again" button
              ElevatedButton(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Shown when an admin suspended the account.
class _SuspendedAccountScreen extends StatelessWidget {
  const _SuspendedAccountScreen({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(PageFrame.margin),
        // Card in the middle
        child: Container(
          constraints: const BoxConstraints(maxWidth: PageFrame.maxWidth),
          padding: const EdgeInsets.all(24),
          decoration: AppColors.card(radius: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.block_rounded, color: AppColors.error, size: 52),
              const SizedBox(height: 14),
              // Heading
              Text(
                'Account Suspended',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              // Reason
              Text(
                reason,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
              // "Sign Out" button
              ElevatedButton.icon(
                onPressed: () async {
                  await FirebaseAuth.instance.signOut();
                  UserSession.clear();
                  if (!context.mounted) return;
                  Navigator.pushNamedAndRemoveUntil(
                    context,
                    '/login',
                    (route) => false,
                  );
                },
                icon: const Icon(Icons.logout),
                label: const Text('Sign Out'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
