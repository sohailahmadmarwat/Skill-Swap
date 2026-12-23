import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugPrint, defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../models/student.dart';
import '../models/user_session.dart';
import '../utils/skill_names.dart';
import 'cloud_firestore_services.dart';
import 'firebase_storage_service.dart';
import 'presence.dart';
import 'push_notifications.dart';
import 'user_preferences.dart';

class UnverifiedGoogleAccountException implements Exception {
  const UnverifiedGoogleAccountException();
}

class VerificationCooldownException implements Exception {
  const VerificationCooldownException(this.remaining);

  final Duration remaining;
}

class FirebaseAuthService {
  FirebaseAuthService({FirebaseAuth? auth, CloudFirestoreService? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _firestore = firestore ?? CloudFirestoreService();

  final FirebaseAuth _auth;
  final CloudFirestoreService _firestore;
  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;

  static Future<void>? _googleSignInInitialization;
  static final Map<String, DateTime> _verificationEmailSentAt = {};

  User? get currentUser => _auth.currentUser;

  static const _googleClientId = String.fromEnvironment(
    'GOOGLE_SIGN_IN_CLIENT_ID',
  );
  static const _googleServerClientId = String.fromEnvironment(
    'GOOGLE_SIGN_IN_SERVER_CLIENT_ID',
    // Public web client ID of the skill-swap-89bf0 Firebase project. Android
    // sign-in needs it, and google-services.json does not include one.
    defaultValue:
        '610023673672-681pe8agl81k7idvpg5dr1fgsdilu355.apps.googleusercontent.com',
  );

  bool get supportsGoogleSignIn =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  Future<Student?> signIn({
    required String email,
    required String password,
    bool rememberMe = true,
  }) async {
    if (kIsWeb) {
      await _auth.setPersistence(
        rememberMe ? Persistence.LOCAL : Persistence.NONE,
      );
    }
    final credential = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = await _reloadUser(_requireUser(credential.user, 'signed-in'));
    if (!user.emailVerified) return null;
    await user.getIdToken(true);
    return _loadOrCreateProfile(user);
  }

  Future<Student> signInWithGoogle() async {
    if (kIsWeb) {
      final credential = await _auth.signInWithPopup(GoogleAuthProvider());
      return _loadGoogleProfile(
        _requireUser(credential.user, 'Google signed-in'),
      );
    }
    if (!supportsGoogleSignIn) {
      throw UnsupportedError(
        'Google Sign-In is supported on Android, iOS, macOS, and web.',
      );
    }

    final userCredential = await _auth.signInWithCredential(
      await _googleCredential(),
    );
    return _loadGoogleProfile(
      _requireUser(userCredential.user, 'Google signed-in'),
    );
  }

  Future<AuthCredential> _googleCredential() async {
    _googleSignInInitialization ??= _googleSignIn.initialize(
      clientId: _googleClientId.isEmpty ? null : _googleClientId,
      serverClientId: _googleServerClientId.isEmpty
          ? null
          : _googleServerClientId,
    );
    await _googleSignInInitialization;

    final googleUser = await _googleSignIn.authenticate();
    final idToken = googleUser.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Google Sign-In returned no ID token.');
    }

    return GoogleAuthProvider.credential(idToken: idToken);
  }

  /// True when deleting the account must be confirmed with a password rather
  /// than by signing in with Google again.
  bool get usesPassword =>
      _auth.currentUser?.providerData.any(
        (provider) => provider.providerId == EmailAuthProvider.PROVIDER_ID,
      ) ??
      false;

  String? get currentEmail => _auth.currentUser?.email;

  /// Firebase allows changing the sign-in only just after the password was
  /// entered, so it is always asked for again.
  Future<User> _confirmPassword(String password) async {
    final user = _requireUser(_auth.currentUser, 'signed-in');
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: user.email ?? '', password: password),
    );
    return user;
  }

  /// Sends a link to [newEmail]. The address changes when the link is opened,
  /// so a typing mistake can never lock anyone out.
  Future<void> changeEmail({
    required String password,
    required String newEmail,
  }) async {
    final user = await _confirmPassword(password);
    await user.verifyBeforeUpdateEmail(newEmail.trim());
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = await _confirmPassword(currentPassword);
    await user.updatePassword(newPassword);
  }

  /// Confirms identity first, so nothing is erased unless the final step
  /// (removing the sign-in itself) is also allowed.
  Future<void> deleteAccount({String? password}) async {
    final user = _requireUser(_auth.currentUser, 'signed-in');
    if (usesPassword) {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(
          email: user.email ?? '',
          password: password ?? '',
        ),
      );
    } else if (kIsWeb) {
      await user.reauthenticateWithPopup(GoogleAuthProvider());
    } else {
      await user.reauthenticateWithCredential(await _googleCredential());
    }
    await FirebaseStorageService(auth: _auth).deleteProfileImages(user.uid);
    await _firestore.deleteCurrentUserData();
    await user.delete();
    await UserPreferences.instance.eraseLocalData();
    UserSession.clear();
  }

  Future<Student> _loadGoogleProfile(User user) async {
    final refreshedUser = await _reloadUser(user);
    if (!refreshedUser.emailVerified) {
      await _auth.signOut();
      UserSession.clear();
      throw const UnverifiedGoogleAccountException();
    }
    await refreshedUser.getIdToken(true);
    return _loadOrCreateProfile(refreshedUser);
  }

  Future<void> sendVerificationEmail() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Sign in before requesting verification.');
    }
    final remaining = verificationCooldownRemaining();
    if (remaining > Duration.zero) {
      throw VerificationCooldownException(remaining);
    }
    _verificationEmailSentAt[user.uid] = DateTime.now();
    await user.sendEmailVerification();
  }

  Duration verificationCooldownRemaining() {
    final user = _auth.currentUser;
    if (user == null) return Duration.zero;
    final sentAt = _verificationEmailSentAt[user.uid];
    if (sentAt == null) return Duration.zero;
    const cooldown = Duration(seconds: 60);
    final remaining = cooldown - DateTime.now().difference(sentAt);
    return remaining.isNegative ? Duration.zero : remaining;
  }

  Future<Student?> refreshVerificationAndLoadProfile({
    String? department,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return null;
    final refreshedUser = await _reloadUser(user);
    if (!refreshedUser.emailVerified) return null;
    await refreshedUser.getIdToken(true);
    return _loadOrCreateProfile(refreshedUser, department: department);
  }

  Future<void> sendPasswordResetEmail(String email) {
    return _auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> updateCurrentUserDisplayName({
    required String uid,
    required String name,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('The authenticated user does not match this profile.');
    }
    final refreshedUser = await _reloadUser(user);
    if (!refreshedUser.emailVerified) {
      throw StateError('Verify your email before editing your profile.');
    }
    await refreshedUser.updateDisplayName(name);
  }

  Future<void> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = _requireUser(credential.user, 'created');

    final cleanName = name.trim();
    await user.updateDisplayName(cleanName);
    await sendVerificationEmail();
  }

  Future<Student?> restoreCurrentUser() async {
    final user = await _auth.authStateChanges().first;
    if (user == null) return null;
    if (user.emailVerified) {
      // Start from what this device already knows. VerifiedUserGate checks the
      // account online once the first screen is open.
      final saved = await _firestore.getSavedProfile(user.uid);
      if (saved != null) {
        unawaited(_refreshSession(user));
        return saved;
      }
    }
    final refreshedUser = await _reloadUser(user);
    if (!refreshedUser.emailVerified) {
      if (refreshedUser.providerData.any(
        (provider) => provider.providerId == GoogleAuthProvider.PROVIDER_ID,
      )) {
        await signOut();
        throw const UnverifiedGoogleAccountException();
      }
      return null;
    }
    await refreshedUser.getIdToken(true);
    return _loadOrCreateProfile(refreshedUser);
  }

  Future<void> _refreshSession(User user) async {
    try {
      final profile = await _loadOrCreateProfile(user);
      if (_auth.currentUser?.uid == user.uid &&
          UserSession.userId == user.uid) {
        UserSession.updateProfile(profile);
      }
    } catch (error) {
      debugPrint('Profile not refreshed: $error');
    }
  }

  Future<void> signOut() async {
    try {
      await PushNotifications.instance.unregisterDevice().timeout(
        const Duration(seconds: 5),
      );
    } catch (error) {
      // Being offline must never stop someone from signing out.
      debugPrint('Push token not removed: $error');
    }
    try {
      await Presence.instance.stop().timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('Last seen not updated: $error');
    }
    CloudFirestoreService.clearProfileCache();
    await _auth.signOut();
    UserSession.clear();
  }

  Future<User> _reloadUser(User user) async {
    await user.reload();
    return _requireUser(_auth.currentUser, 'refreshed');
  }

  User _requireUser(User? user, String action) {
    if (user == null) {
      throw StateError('Firebase Authentication returned no $action user.');
    }
    return user;
  }

  Future<Student> _loadOrCreateProfile(User user, {String? department}) async {
    if (!user.emailVerified) {
      throw StateError('Verify your email before opening your profile.');
    }
    final existing = await _firestore.getPublicProfile(user.uid);
    if (existing != null) {
      await _firestore.ensurePrivateUser(user.uid, email: user.email);
      if (existing.teachSkillsNeedKeyRefresh ||
          existing.learnSkillsNeedKeyRefresh) {
        return _refreshProfileSkillKeys(user.uid, existing);
      }
      return existing;
    }

    final emailName = user.email?.split('@').first;
    final name = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : (emailName?.isNotEmpty == true ? emailName! : 'Student');
    final profile = _newProfile(
      uid: user.uid,
      name: name,
      department: department,
      image: user.photoURL,
    );
    return _firestore.createUserProfile(user.uid, profile, email: user.email);
  }

  Future<Student> _refreshProfileSkillKeys(String uid, Student existing) async {
    try {
      final cleanTeach = cleanSkillNames(existing.teachSkills);
      final cleanLearn = cleanSkillNames(existing.learnSkills);
      final updated = Student(
        id: uid,
        name: existing.name,
        department: existing.department,
        teaches: cleanTeach.isNotEmpty ? cleanTeach.first : '',
        wants: cleanLearn.isNotEmpty ? cleanLearn.first : '',
        rating: existing.rating,
        reviews: existing.reviews,
        teachSkills: cleanTeach,
        learnSkills: cleanLearn,
        teachSkillKeys: skillNameKeys(cleanTeach),
        learnSkillKeys: skillNameKeys(cleanLearn),
        bio: existing.bio,
        image: existing.image,
        coverPhoto: existing.coverPhoto,
      );
      await _firestore.updateUserProfile(uid, updated);
      return updated;
    } catch (_) {
      return existing;
    }
  }

  Student _newProfile({
    required String uid,
    required String name,
    String? department,
    String? image,
  }) {
    return Student(
      id: uid,
      name: name,
      department: department?.trim().isNotEmpty == true
          ? department!.trim()
          : 'CS - 2nd Year',
      teaches: '',
      wants: '',
      rating: 0,
      reviews: 0,
      teachSkills: const [],
      learnSkills: const [],
      teachSkillKeys: const [],
      learnSkillKeys: const [],
      bio: '',
      image: image,
    );
  }
}
