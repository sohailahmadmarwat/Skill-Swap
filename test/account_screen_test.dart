import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/screens/account_screen.dart';
import 'package:skill_swap/screens/legal_screen.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';
import 'package:skill_swap/services/firebase_auth_service.dart';
import 'package:skill_swap/services/user_preferences.dart';
import 'package:skill_swap/widgets/app_bootstrap.dart';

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

class _FakeFirestoreService extends CloudFirestoreService {
  _FakeFirestoreService()
    : super(auth: _FakeAuth(), firestore: _UnusedFirestore());

  final Set<String> blocked = {};
  Object? blockError;

  @override
  Future<Set<String>> getBlockedUserIds() async => {...blocked};

  @override
  Future<void> blockUser(String targetUid) async {
    if (blockError != null) throw blockError!;
    blocked.add(targetUid);
  }

  @override
  Future<void> unblockUser(String targetUid) async => blocked.remove(targetUid);

  @override
  Future<Student?> getPublicProfile(String uid) async => Student(
    id: uid,
    name: 'Blocked Person',
    department: 'CS',
    teaches: '',
    wants: '',
    rating: 0,
  );
}

class _FakeAuthService extends FirebaseAuthService {
  _FakeAuthService(CloudFirestoreService firestore)
    : super(auth: _FakeAuth(), firestore: firestore);

  final List<String?> deletions = [];
  Object? deleteError;

  @override
  bool get usesPassword => true;

  @override
  Future<void> deleteAccount({String? password}) async {
    deletions.add(password);
    if (deleteError != null) throw deleteError!;
  }
}

void main() {
  late _FakeFirestoreService firestore;
  late _FakeAuthService auth;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    firestore = _FakeFirestoreService();
    auth = _FakeAuthService(firestore);
    UserPreferences.instance
      ..resetForTest()
      ..blockServiceOverride = firestore;
  });

  tearDown(() => UserPreferences.instance.resetForTest());

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AccountScreen(authService: auth, firestoreService: firestore),
        routes: {'/login': (_) => const Scaffold(body: Text('Login route'))},
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> submitPassword(WidgetTester tester, String password) async {
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('deleteAccountButton')),
      120,
    );
    await tester.tap(find.byKey(const ValueKey('deleteAccountButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('deleteAccountPassword')),
      password,
    );
    await tester.tap(find.byKey(const ValueKey('confirmDeleteAccount')));
    await tester.pumpAndSettle();
  }

  testWidgets('deleting needs a password and ends at the login screen', (
    tester,
  ) async {
    await open(tester);
    await submitPassword(tester, '');
    expect(auth.deletions, isEmpty);
    expect(find.text('Enter your password to continue.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('deleteAccountPassword')),
      'secret',
    );
    await tester.tap(find.byKey(const ValueKey('confirmDeleteAccount')));
    await tester.pumpAndSettle();
    expect(auth.deletions, ['secret']);
    expect(find.text('Login route'), findsOneWidget);
  });

  testWidgets('a wrong password keeps the account and says so', (tester) async {
    auth.deleteError = FirebaseAuthException(code: 'invalid-credential');
    await open(tester);
    await submitPassword(tester, 'nope');
    expect(find.textContaining('Nothing was deleted'), findsOneWidget);
    expect(find.byKey(const ValueKey('deleteAccountButton')), findsOneWidget);
  });

  testWidgets('lists blocked students from the server and unblocks them', (
    tester,
  ) async {
    firestore.blocked.add('blocked-uid');
    await open(tester);
    expect(find.text('Blocked Person'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('unblock-blocked-uid')));
    await tester.pumpAndSettle();
    expect(firestore.blocked, isEmpty);
    expect(find.text('You have not blocked anyone.'), findsOneWidget);
  });

  test('a block the server refuses is not shown as blocked', () async {
    firestore.blockError = StateError('offline');
    await expectLater(
      UserPreferences.instance.block('someone'),
      throwsStateError,
    );
    expect(UserPreferences.instance.isBlocked('someone'), isFalse);
  });

  test('favourites survive a restart', () async {
    await UserPreferences.instance.ensureLoaded();
    await UserPreferences.instance.toggleFavorite('friend');
    UserPreferences.instance.resetForTest();
    await UserPreferences.instance.ensureLoaded();
    expect(UserPreferences.instance.isFavorite('friend'), isTrue);
  });

  test('web legal pages match the text in the app', () {
    String page(String name) =>
        File('web/$name.html').readAsStringSync().replaceAll('&amp;', '&');
    for (final section in privacySections) {
      expect(page('privacy'), contains(section.body));
    }
    for (final section in termsSections) {
      expect(page('terms'), contains(section.body));
    }
  });

  testWidgets('a failed start offers a retry that works', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      AppBootstrap(
        initialize: () async {
          attempts++;
          if (attempts == 1) throw StateError('offline');
        },
        child: const MaterialApp(home: Text('Ready')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsOneWidget);
  });
}
