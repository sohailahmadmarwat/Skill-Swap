import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../services/firebase_auth_service.dart';
import '../theme/colors.dart';
import '../widgets/page_frame.dart';

// Screen 2: Login & Sign Up Screen (1 of 5 Fully Functional Screens)
// Demonstrates: StatefulWidget, setState, TextEditingController, Form validation with
// Dart Records: (bool, String), Conditional operator, Row, Column, Container,
// Buttons, Icons, GestureDetector, and Navigation.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final FirebaseAuthService _authService = FirebaseAuthService();

  // Mode flag: true for Login, false for Sign Up
  bool _isLogin = true;

  // TextEditingControllers: Reads user inputs
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _deptController = TextEditingController();

  // State variables changed with setState
  bool _obscurePassword = true;
  bool _rememberMe = true;
  bool _isSubmitting = false;
  String? _emailError;
  String? _passwordError;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _isSubmitting = true;
    _restoreAuthenticatedSession();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _deptController.dispose();
    super.dispose();
  }

  // Dart Records: Function returning a Record (bool isValid, String errorMessage)
  (bool, String) _validateEmail(String email) {
    if (email.trim().isEmpty) return (false, 'Email is required');
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim())) {
      return (false, 'Enter a valid email address');
    }
    return (true, '');
  }

  (bool, String) _validatePassword(String password) {
    if (password.isEmpty) return (false, 'Password is required');
    if (password.length < 6) return (false, 'At least 6 characters required');
    return (true, '');
  }

  (bool, String) _validateName(String name) {
    if (name.trim().isEmpty) return (false, 'Full name is required');
    return (true, '');
  }

  Future<void> _restoreAuthenticatedSession() async {
    try {
      final profile = await _authService.restoreCurrentUser();
      if (profile == null) {
        final user = _authService.currentUser;
        if (user != null && !user.emailVerified && mounted) {
          Navigator.pushReplacementNamed(context, '/verify-email');
        }
        return;
      }
      _activateProfile(profile);
      if (!mounted) return;
      Navigator.pushReplacementNamed(context, '/home');
    } on FirebaseAuthException catch (error) {
      _showError(_authErrorMessage(error));
    } on UnverifiedGoogleAccountException {
      _showError(
        'This Google account is not verified. Verify it with Google, then sign in again.',
      );
    } on FirebaseException catch (error) {
      _showError(_profileErrorMessage(error, action: 'loading'));
    } on FormatException catch (error) {
      _showError(error.message);
    } on StateError catch (error) {
      _showError(error.message);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      final profile = await _authService.signInWithGoogle();
      _activateProfile(profile);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surface,
          content: Text(
            'Welcome back, ${UserSession.currentUser.name}!',
            style: TextStyle(color: AppColors.accent),
          ),
        ),
      );
      Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
    } on UnverifiedGoogleAccountException {
      _showError(
        'This Google account is not verified. Verify it with Google, then sign in again.',
      );
    } on GoogleSignInException catch (error) {
      if (error.code != GoogleSignInExceptionCode.canceled &&
          error.code != GoogleSignInExceptionCode.interrupted) {
        debugPrint('Google sign-in failed: $error');
        _showError(
          'Google sign-in did not work. Try again, or use your email and password.',
        );
      }
    } on FirebaseAuthException catch (error) {
      _showError(_authErrorMessage(error));
    } on FirebaseException catch (error) {
      _showError(_profileErrorMessage(error, action: 'loading'));
    } on FormatException catch (error) {
      _showError(error.message);
    } on StateError catch (error) {
      _showError(error.message.toString());
    } on UnsupportedError catch (error) {
      _showError(error.message ?? 'Google Sign-In is not supported here.');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _sendPasswordReset() async {
    if (_isSubmitting) return;
    final (emailOk, emailMessage) = _validateEmail(_emailController.text);
    setState(() => _emailError = emailOk ? null : emailMessage);
    if (!emailOk) return;

    setState(() => _isSubmitting = true);
    try {
      await _authService.sendPasswordResetEmail(_emailController.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password reset email sent. Check your inbox.'),
        ),
      );
    } on FirebaseAuthException catch (error) {
      _showError(_authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _activateProfile(Student profile) {
    final uid = profile.id;
    if (uid == null) {
      throw StateError('The loaded profile has no user ID.');
    }
    UserSession.setAuthenticatedUser(uid: uid, profile: profile);
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _authErrorMessage(FirebaseAuthException error) {
    return switch (error.code) {
      'email-already-in-use' => 'An account already exists for this email.',
      'invalid-email' => 'Enter a valid email address.',
      'operation-not-allowed' =>
        'Email/password sign-up is disabled. Enable the Email/Password provider in Firebase Authentication.',
      'invalid-credential' ||
      'user-not-found' ||
      'wrong-password' => 'The email or password is incorrect.',
      'weak-password' => 'Choose a stronger password.',
      'network-request-failed' =>
        'Check your internet connection and try again.',
      _ => _messageWithCode('Authentication failed', error.message, error.code),
    };
  }

  String _profileErrorMessage(
    FirebaseException error, {
    required String action,
  }) {
    return switch (error.code) {
      'permission-denied' =>
        'Firebase Authentication succeeded, but Firestore denied $action your profile. Check the rules for publicProfiles/{uid} and users/{uid}. (permission-denied)',
      'unavailable' =>
        'Could not reach Cloud Firestore while $action your profile. Check your connection. (unavailable)',
      _ => _messageWithCode(
        'Could not $action your Firestore profile',
        error.message,
        error.code,
      ),
    };
  }

  String _messageWithCode(String fallback, String? message, String code) {
    final detail = message?.trim();
    if (detail == null || detail.isEmpty || detail.toLowerCase() == 'error') {
      return '$fallback ($code).';
    }
    return '$fallback ($code): $detail';
  }

  // Handle form submission (Login or Sign Up)
  Future<void> _submit() async {
    if (_isSubmitting) return;
    final (emailOk, emailMsg) = _validateEmail(_emailController.text);
    final (passwordOk, passwordMsg) = _validatePassword(
      _passwordController.text,
    );
    final (nameOk, nameMsg) = !_isLogin
        ? _validateName(_nameController.text)
        : (true, '');

    // setState updates errors on the screen
    setState(() {
      _emailError = emailOk ? null : emailMsg;
      _passwordError = passwordOk ? null : passwordMsg;
      _nameError = nameOk ? null : nameMsg;
    });

    if (!emailOk || !passwordOk || !nameOk) return;

    setState(() => _isSubmitting = true);
    try {
      if (_isLogin) {
        final profile = await _authService.signIn(
          email: _emailController.text,
          password: _passwordController.text,
          rememberMe: _rememberMe,
        );
        if (profile == null) {
          if (!mounted) return;
          Navigator.pushReplacementNamed(context, '/verify-email');
          return;
        }
        _activateProfile(profile);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.surface,
            content: Text(
              'Welcome back, ${UserSession.currentUser.name}!',
              style: TextStyle(color: AppColors.accent),
            ),
          ),
        );
        Navigator.pushReplacementNamed(context, '/home');
      } else {
        await _authService.signUp(
          name: _nameController.text,
          email: _emailController.text,
          password: _passwordController.text,
        );
        if (!mounted) return;
        Navigator.pushReplacementNamed(
          context,
          '/verify-email',
          arguments: {'department': _deptController.text.trim()},
        );
      }
    } on FirebaseAuthException catch (error) {
      final user = _authService.currentUser;
      if (user != null && !user.emailVerified && mounted) {
        Navigator.pushReplacementNamed(
          context,
          '/verify-email',
          arguments: {
            'department': _deptController.text.trim(),
            'initialMessage': error.code == 'too-many-requests'
                ? 'Too many requests. Please wait a little while before trying again.'
                : 'We could not send the verification email. You can try again below.',
          },
        );
      } else {
        _showError(_authErrorMessage(error));
      }
    } on FirebaseException catch (error) {
      _showError(_profileErrorMessage(error, action: 'saving'));
    } on FormatException catch (error) {
      _showError(error.message);
    } on StateError catch (error) {
      final user = _authService.currentUser;
      if (user != null && !user.emailVerified && mounted) {
        Navigator.pushReplacementNamed(
          context,
          '/verify-email',
          arguments: {'department': _deptController.text.trim()},
        );
      } else {
        _showError(error.message);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  // Shared InputDecoration helper
  InputDecoration _inputDecoration({
    required String hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
    String? errorText,
    String? helperText,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(color: AppColors.textSecondary, fontSize: 14),
      helperText: helperText,
      helperStyle: TextStyle(color: AppColors.textSecondary, fontSize: 12),
      errorText: errorText,
      errorMaxLines: 2,
      prefixIcon: Icon(prefixIcon, color: AppColors.primary, size: 20),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.border, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.accent, width: 1.8),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.error, width: 1.4),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.error, width: 1.8),
      ),
    );
  }

  /// The label above a text box, with a red star when it is required.
  Widget _buildFieldLabel(String label, {bool requiredField = false}) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 6),
      child: Row(
        children: [
          // The label
          Text(
            label,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (requiredField)
            // Red star
            Text(
              ' *',
              style: TextStyle(
                color: AppColors.error,
                fontSize: 13.5,
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    );
  }

  /// Draws the page. The same page is Login or Sign Up, see [_isLogin].
  @override
  Widget build(BuildContext context) {
    // The whole page
    return Scaffold(
      body: SafeArea(
        // Scrolls when the keyboard is open
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: PageFrame.margin,
            vertical: 20,
          ),
          child: Center(
            // Keeps the form narrow on a wide screen
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: PageFrame.maxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 8),

                  // Header: Title on Left, SkillSwap Logo on Right
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Heading
                            Text(
                              _isLogin ? 'Welcome Back' : 'Create Account',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 6),
                            // Line below the heading; it differs for Login and
                            // Sign Up
                            Text(
                              _isLogin
                                  ? 'Sign in with your email to exchange skills.'
                                  : 'Create a free account to teach and learn skills.',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      // Round logo
                      Container(
                        width: 58,
                        height: 58,
                        decoration: const BoxDecoration(shape: BoxShape.circle),
                        child: ClipOval(
                          child: Image.asset(
                            'assets/images/logo.png',
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // Pill Tab Switcher: [ Login | Sign Up ]
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        // "Login" tab
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: _isLogin,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(11),
                              onTap: () {
                                setState(() {
                                  _isLogin = true;
                                  _emailError = null;
                                  _passwordError = null;
                                  _nameError = null;
                                });
                              },
                              // Teal when selected
                              child: Container(
                                height: 48,
                                decoration: BoxDecoration(
                                  color: _isLogin ? AppColors.primary : null,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Center(
                                  child: Text(
                                    'Login',
                                    style: TextStyle(
                                      color: _isLogin
                                          ? AppColors.onPrimary
                                          : AppColors.textSecondary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        // "Sign Up" tab
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: !_isLogin,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(11),
                              onTap: () {
                                setState(() {
                                  _isLogin = false;
                                  _emailError = null;
                                  _passwordError = null;
                                  _nameError = null;
                                });
                              },
                              // Teal when selected
                              child: Container(
                                height: 48,
                                decoration: BoxDecoration(
                                  color: !_isLogin ? AppColors.primary : null,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Center(
                                  child: Text(
                                    'Sign Up',
                                    style: TextStyle(
                                      color: !_isLogin
                                          ? AppColors.onPrimary
                                          : AppColors.textSecondary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Extra Sign Up Fields
                  if (!_isLogin) ...[
                    _buildFieldLabel('Full Name', requiredField: true),
                    // Full name, checked while signing up
                    TextField(
                      controller: _nameController,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) {
                        if (_nameError != null) {
                          setState(() => _nameError = null);
                        }
                      },
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                      ),
                      decoration: _inputDecoration(
                        hintText: 'e.g. Ayesha Khan',
                        prefixIcon: Icons.person_outline,
                        errorText: _nameError,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildFieldLabel('Department & Year (Optional)'),
                    // Department and year (optional)
                    TextField(
                      controller: _deptController,
                      textInputAction: TextInputAction.next,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                      ),
                      decoration: _inputDecoration(
                        hintText: 'e.g. Computer Science - 2nd Year',
                        prefixIcon: Icons.school_outlined,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Email TextField
                  _buildFieldLabel('Email Address', requiredField: true),
                  TextField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) {
                      if (_emailError != null) {
                        setState(() => _emailError = null);
                      }
                    },
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                    ),
                    decoration: _inputDecoration(
                      hintText: 'you@example.com',
                      prefixIcon: Icons.email_outlined,
                      errorText: _emailError,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Password TextField with Eye Toggle
                  _buildFieldLabel('Password', requiredField: true),
                  TextField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) {
                      if (_passwordError != null) {
                        setState(() => _passwordError = null);
                      }
                    },
                    onSubmitted: (_) {
                      if (!_isSubmitting) _submit();
                    },
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                    ),
                    decoration: _inputDecoration(
                      hintText: _isLogin
                          ? 'Enter your password'
                          : 'Choose a password (6+ characters)',
                      helperText: _isLogin
                          ? null
                          : 'Use at least 6 characters so your account stays safe.',
                      prefixIcon: Icons.lock_outline,
                      errorText: _passwordError,
                      // Eye button: show or hide the password
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? 'Show password'
                            : 'Hide password',
                        onPressed: () {
                          setState(() {
                            _obscurePassword = !_obscurePassword;
                          });
                        },
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                          color: AppColors.textSecondary,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Remember Me (web) & Forgot Password Row (all platforms)
                  if (_isLogin)
                    Row(
                      mainAxisAlignment: kIsWeb
                          ? MainAxisAlignment.spaceBetween
                          : MainAxisAlignment.end,
                      children: [
                        // "Keep me signed in", only on the website
                        if (kIsWeb)
                          Semantics(
                            checked: _rememberMe,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                setState(() {
                                  _rememberMe = !_rememberMe;
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 2,
                                ),
                                child: Row(
                                  children: [
                                    // The whole row is the control.
                                    ExcludeSemantics(
                                      child: IgnorePointer(
                                        child: SizedBox(
                                          height: 24,
                                          width: 24,
                                          // The tick box
                                          child: Checkbox(
                                            value: _rememberMe,
                                            activeColor: AppColors.primary,
                                            checkColor: AppColors.onPrimary,
                                            side: BorderSide(
                                              color: AppColors.textSecondary,
                                              width: 1.5,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                            ),
                                            onChanged: (_) {},
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    // Text next to the tick box
                                    Text(
                                      'Keep me signed in',
                                      style: TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        // "Forgot Password?" sends a reset email
                        TextButton(
                          key: const ValueKey('forgotPasswordButton'),
                          onPressed: _isSubmitting ? null : _sendPasswordReset,
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.accent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          child: const Text(
                            'Forgot Password?',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    // Sign Up: note about the verification email
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          // Icon
                          Icon(
                            Icons.verified_user_outlined,
                            color: AppColors.primary,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            // Text of the note
                            child: Text(
                              'We will send a verification link to your email to keep SkillSwap safe.',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12.5,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 22),

                  // Main button: Log In / Create Account
                  Container(
                    width: double.infinity,
                    height: 54,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _isSubmitting ? null : _submit,
                      // Spinner while busy, otherwise the button text
                      child: _isSubmitting
                          ? SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: AppColors.onPrimary,
                              ),
                            )
                          : Text(
                              _isLogin ? 'Log In' : 'Create Free Account',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: AppColors.onPrimary,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 22),

                  if (_authService.supportsGoogleSignIn) ...[
                    // Line with "or continue quickly with" in the middle
                    Row(
                      children: [
                        Expanded(child: Divider(color: AppColors.border)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'or continue quickly with',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        Expanded(child: Divider(color: AppColors.border)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _buildSocialButton(
                      label: 'Continue with Google',
                      icon: Icons.g_mobiledata_rounded,
                      iconColor: AppColors.textPrimary,
                      onTap: _isSubmitting ? null : _signInWithGoogle,
                    ),
                    const SizedBox(height: 20),
                  ],

                  // Bottom Account Toggle Button
                  Center(
                    // Switches between Login and Sign Up
                    child: TextButton(
                      onPressed: () {
                        setState(() {
                          _isLogin = !_isLogin;
                          _emailError = null;
                          _passwordError = null;
                          _nameError = null;
                        });
                      },
                      // Normal text followed by a coloured part
                      child: RichText(
                        text: TextSpan(
                          text: _isLogin
                              ? "New to SkillSwap? "
                              : "Already have an account? ",
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 14,
                          ),
                          children: [
                            TextSpan(
                              text: _isLogin ? 'Create Account' : 'Log In',
                              style: TextStyle(
                                color: AppColors.accent,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Terms and privacy links
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'By continuing you agree to our',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                      // "Terms of Use" link
                      TextButton(
                        onPressed: () => Navigator.pushNamed(context, '/terms'),
                        child: const Text('Terms of Use'),
                      ),
                      // "Privacy Policy" link
                      TextButton(
                        onPressed: () =>
                            Navigator.pushNamed(context, '/privacy'),
                        child: const Text('Privacy Policy'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Helper widget function for social login buttons
  Widget _buildSocialButton({
    required String label,
    required IconData icon,
    required Color iconColor,
    required VoidCallback? onTap,
    String? disabledMessage,
  }) {
    // The button: white or dark box with an icon and text
    final button = Container(
      height: 50,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Material(
        color: Colors.transparent,
        // Makes the button tappable
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: iconColor, size: 24),
              const SizedBox(width: 8),
              // Button text
              Text(
                label,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final disabledButton = onTap == null
        ? Opacity(opacity: 0.55, child: button)
        : button;
    return disabledMessage == null
        ? disabledButton
        : Tooltip(message: disabledMessage, child: disabledButton);
  }
}
