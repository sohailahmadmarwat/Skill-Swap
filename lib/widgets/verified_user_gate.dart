import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/user_session.dart';
import '../screens/email_verification_screen.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';

enum _AccessState {
  verified,
  suspended,
  unverified,
  signedOut,
  googleUnverified,
  error,
}

class VerifiedUserGate extends StatefulWidget {
  const VerifiedUserGate({super.key, required this.child});

  final Widget child;

  @override
  State<VerifiedUserGate> createState() => _VerifiedUserGateState();
}

class _VerifiedUserGateState extends State<VerifiedUserGate> {
  late Future<_AccessState> _accessFuture;
  String? _errorMessage;
  String? _suspensionReason;

  @override
  void initState() {
    super.initState();
    _accessFuture = _checkAccess();
  }

  Future<_AccessState> _checkAccess() async {
    try {
      final auth = FirebaseAuth.instance;
      final user = auth.currentUser;
      if (user == null) return _AccessState.signedOut;
      await user.reload();
      final refreshedUser = auth.currentUser;
      if (refreshedUser == null) return _AccessState.signedOut;
      if (refreshedUser.emailVerified) {
        await refreshedUser.getIdToken(true);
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

  @override
  Widget build(BuildContext context) => FutureBuilder<_AccessState>(
    future: _accessFuture,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(
          backgroundColor: Colors.transparent,
          body: Center(child: CircularProgressIndicator()),
        );
      }
      return switch (snapshot.data) {
        _AccessState.verified => widget.child,
        _AccessState.suspended => _SuspendedAccountScreen(
          reason:
              _suspensionReason ??
              'Your account has been suspended by an administrator.',
        ),
        _AccessState.unverified => const EmailVerificationScreen(),
        _AccessState.signedOut => const _SignedOutMessage(),
        _AccessState.googleUnverified => const _SignedOutMessage(
          message:
              'This Google account is not verified. Verify it with Google, then sign in again.',
        ),
        _AccessState.error => _GateError(
          message: _errorMessage ?? 'Could not confirm your sign-in.',
          onRetry: _retry,
        ),
        null => _GateError(
          message: 'Could not confirm your sign-in.',
          onRetry: _retry,
        ),
      };
    },
  );
}

class _SignedOutMessage extends StatelessWidget {
  const _SignedOutMessage({
    this.message = 'Please sign in with a verified account to continue.',
  });

  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 16),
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
  );
}

class _GateError extends StatelessWidget {
  const _GateError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    ),
  );
}

class _SuspendedAccountScreen extends StatelessWidget {
  const _SuspendedAccountScreen({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(24),
          decoration: AppColors.glassBoxDecoration(radius: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.block_rounded,
                color: Colors.redAccent,
                size: 52,
              ),
              const SizedBox(height: 14),
              const Text(
                'Account Suspended',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                reason,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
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
