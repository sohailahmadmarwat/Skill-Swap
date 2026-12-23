import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../services/firebase_auth_service.dart';
import '../theme/colors.dart';
import '../widgets/page_frame.dart';

// Screen 1: Splash Screen
// Demonstrates: StatelessWidget, Stack, Container, BoxDecoration, Image.asset,
// Column, SizedBox, ElevatedButton, Text, and Navigation.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.sessionRestorer, this.reopen});

  final Future<Student?> Function()? sessionRestorer;

  /// The screen to open on top of Home once sign-in is restored.
  final String? reopen;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _checkingSession = true;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      final authService = widget.sessionRestorer == null
          ? FirebaseAuthService()
          : null;
      final profile =
          await (widget.sessionRestorer?.call() ??
              authService!.restoreCurrentUser());
      if (profile == null) {
        final user = authService?.currentUser;
        if (mounted && user != null && !user.emailVerified) {
          Navigator.pushReplacementNamed(context, '/verify-email');
        }
        return;
      }
      if (!mounted) return;

      final uid = profile.id;
      if (uid == null) {
        throw StateError('The loaded profile has no user ID.');
      }
      UserSession.setAuthenticatedUser(uid: uid, profile: profile);
      final navigator = Navigator.of(context);
      navigator.pushReplacementNamed('/home');
      if (widget.reopen case final screen?) navigator.pushNamed(screen);
    } on FirebaseAuthException catch (error) {
      _showRestoreError(error.message ?? 'Could not restore your sign-in.');
    } on UnverifiedGoogleAccountException {
      _showRestoreError(
        'This Google account is not verified. Verify it with Google, then sign in again.',
      );
    } on FirebaseException catch (error) {
      _showRestoreError(
        error.message ?? 'Could not load your profile (${error.code}).',
      );
    } on FormatException catch (error) {
      _showRestoreError(error.message);
    } on StateError catch (error) {
      _showRestoreError(error.message.toString());
    } finally {
      if (mounted) {
        setState(() => _checkingSession = false);
      }
    }
  }

  void _showRestoreError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    // The whole page
    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  // Scrolls on a very small phone
                  physics: const BouncingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      // Keeps the page narrow on a wide screen
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: PageFrame.maxWidth,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: PageFrame.margin,
                            vertical: 20,
                          ),
                          // Logo, name, slogan, button and status below each
                          // other
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Logo
                              Container(
                                width: 160,
                                height: 160,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                ),
                                child: ClipOval(
                                  child: Image.asset(
                                    'assets/images/logo.png',
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              // App name
                              Text(
                                'SkillSwap',
                                style: TextStyle(
                                  fontSize: 38,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              const SizedBox(height: 8),
                              // Slogan
                              Text(
                                'Teach what you know. Learn what you want — free for every learner.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 20),

                              const SizedBox(height: 20),

                              // Get Started button
                              Container(
                                width: double.infinity,
                                height: 54,
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  onPressed: () {
                                    Navigator.pushReplacementNamed(
                                      context,
                                      '/login',
                                    );
                                  },
                                  // Text and arrow inside the button
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        'Get Started',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.onPrimary,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Icon(
                                        Icons.arrow_forward_rounded,
                                        color: AppColors.onPrimary,
                                        size: 20,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),

                              if (_checkingSession)
                                // Shown while the saved sign-in is checked
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    // Small spinner
                                    SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.accent,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    // Text next to the spinner
                                    Text(
                                      'Checking your account...',
                                      style: TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                )
                              else
                                // Short teal line as decoration
                                Container(
                                  width: 70,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: AppColors.primary,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
