import 'student.dart';

// UserSession: Central session management for the authenticated user.
// Demonstrates: Dart Classes, static variables, methods, String processing,
// and null safety.
class UserSession {
  static const Student _signedOutUser = Student(
    name: 'Guest',
    department: '',
    teaches: '',
    wants: '',
    rating: 0,
  );

  // Screens can retain a non-null profile while no authenticated user is active.
  static Student currentUser = _signedOutUser;
  static String? userId;

  static void setAuthenticatedUser({
    required String uid,
    required Student profile,
  }) {
    if (uid.isEmpty || profile.id != uid) {
      throw ArgumentError(
        'The profile ID must match the authenticated user ID.',
      );
    }
    userId = uid;
    currentUser = profile;
  }

  static void clear() {
    userId = null;
    currentUser = _signedOutUser;
  }

  // Update profile from Edit Profile screen
  static void updateProfile(Student updated) {
    if (userId == null || updated.id != userId) {
      throw StateError('Cannot update a profile outside the active session.');
    }
    currentUser = updated;
  }
}
