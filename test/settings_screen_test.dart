import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/screens/settings_screen.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';
import 'package:skill_swap/services/firebase_auth_service.dart';

class _FakeAuth implements FirebaseAuth {
  @override
  User? get currentUser => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends FirebaseAuthService {
  _FakeAuthService({this.usesPassword = true})
    : super(
        auth: _FakeAuth(),
        firestore: CloudFirestoreService(
          auth: _FakeAuth(),
          firestore: _UnusedFirestore(),
        ),
      );

  @override
  final bool usesPassword;

  final List<(String, String)> emails = [];
  final List<(String, String)> passwords = [];
  Object? error;

  @override
  String? get currentEmail => 'old@example.test';

  @override
  Future<void> changeEmail({
    required String password,
    required String newEmail,
  }) async {
    if (error != null) throw error!;
    emails.add((password, newEmail));
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (error != null) throw error!;
    passwords.add((currentPassword, newPassword));
  }
}

void main() {
  Finder key(String value) => find.byKey(ValueKey(value));
  Finder input(String value) =>
      find.descendant(of: key(value), matching: find.byType(TextField));

  Future<void> open(WidgetTester tester, _FakeAuthService auth) async {
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(authService: auth)),
    );
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(key('accountDialogSave'));
    await tester.pumpAndSettle();
  }

  testWidgets('changes the password after checking every field', (
    tester,
  ) async {
    final auth = _FakeAuthService();
    await open(tester, auth);
    await tester.tap(key('changePasswordRow'));
    await tester.pumpAndSettle();

    await save(tester);
    expect(find.text('Enter your current password.'), findsOneWidget);
    expect(find.text('Use at least 6 characters.'), findsOneWidget);

    await tester.enterText(input('currentPasswordField'), 'old-secret');
    await tester.enterText(input('newPasswordField'), 'new-secret');
    await tester.enterText(input('repeatPasswordField'), 'other');
    await save(tester);
    expect(find.textContaining('not the same'), findsOneWidget);
    expect(auth.passwords, isEmpty);

    // A wrong current password keeps the form open.
    await tester.enterText(input('repeatPasswordField'), 'new-secret');
    auth.error = FirebaseAuthException(code: 'wrong-password');
    await save(tester);
    expect(key('accountDialogError'), findsOneWidget);
    expect(find.textContaining('is not correct'), findsOneWidget);

    auth.error = null;
    await save(tester);
    expect(auth.passwords, [('old-secret', 'new-secret')]);
    expect(find.text('Your password has been changed.'), findsOneWidget);
    expect(key('accountDialogSave'), findsNothing);
  });

  testWidgets('sends a link to the new email address', (tester) async {
    final auth = _FakeAuthService();
    await open(tester, auth);
    expect(find.text('old@example.test'), findsOneWidget);
    await tester.tap(key('changeEmailRow'));
    await tester.pumpAndSettle();

    await tester.enterText(key('newEmailField'), 'OLD@example.test');
    await tester.enterText(input('currentPasswordField'), 'old-secret');
    await save(tester);
    expect(find.text('This is already your email.'), findsOneWidget);

    await tester.enterText(key('newEmailField'), ' new@example.test ');
    await save(tester);
    expect(auth.emails, [('old-secret', 'new@example.test')]);
    expect(find.textContaining('link to new@example.test'), findsOneWidget);
  });

  testWidgets('Google accounts are told where to change them', (tester) async {
    await open(tester, _FakeAuthService(usesPassword: false));
    expect(key('googleAccountNote'), findsOneWidget);
    expect(key('changePasswordRow'), findsNothing);
    expect(key('changeEmailRow'), findsNothing);
  });
}
