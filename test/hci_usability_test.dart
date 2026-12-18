import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/user_session.dart';
import 'package:skill_swap/screens/edit_profile_screen.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';
import 'package:skill_swap/services/firebase_auth_service.dart';
import 'package:skill_swap/widgets/app_drawer.dart';

class _FakeProfileFirestoreService extends Fake
    implements CloudFirestoreService {
  Student? savedProfile;

  @override
  Future<bool> isCurrentUserAdmin() async => false;

  @override
  Future<void> updateUserProfile(String uid, Student student) async {
    savedProfile = student;
  }
}

class _FakeAuthService extends Fake implements FirebaseAuthService {
  String? updatedDisplayName;

  @override
  Future<void> updateCurrentUserDisplayName({
    required String uid,
    required String name,
  }) async {
    updatedDisplayName = name;
  }
}

void main() {
  setUp(() {
    UserSession.setAuthenticatedUser(
      uid: 'uid-hci',
      profile: const Student(
        id: 'uid-hci',
        name: 'Sara Ali',
        department: 'CS - 2nd Year',
        teaches: '',
        wants: '',
        rating: 0.0,
        reviews: 0,
        teachSkills: [],
        learnSkills: [],
      ),
    );
  });

  tearDown(UserSession.clear);

  testWidgets('The menu opens the 3-step guide for new users', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppDrawer(firestoreService: _FakeProfileFirestoreService()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final help = find.byKey(const ValueKey('howItWorksItem'));
    await tester.scrollUntilVisible(
      help,
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(help);
    await tester.pumpAndSettle();

    expect(find.text('How SkillSwap Works'), findsWidgets);
    expect(find.text('Add your skills'), findsOneWidget);
    expect(find.text('Find a match & send a request'), findsOneWidget);
    expect(find.text('Accept, chat, schedule & rate'), findsOneWidget);
  });

  testWidgets(
    'EditProfileScreen auto-saves pending typed skills when tapping Save Changes',
    (tester) async {
      final firestore = _FakeProfileFirestoreService();
      final auth = _FakeAuthService();

      await tester.pumpWidget(
        MaterialApp(
          home: EditProfileScreen(
            firestoreService: firestore,
            authService: auth,
          ),
        ),
      );

      final teachField = find.descendant(
        of: find.byKey(const ValueKey('teachSkillEditor')),
        matching: find.byType(TextField),
      );
      final learnField = find.descendant(
        of: find.byKey(const ValueKey('learnSkillEditor')),
        matching: find.byType(TextField),
      );

      await tester.ensureVisible(teachField);
      await tester.enterText(teachField, 'Flutter');
      await tester.ensureVisible(learnField);
      await tester.enterText(learnField, 'Guitar');

      final saveButton = find.byKey(const ValueKey('editProfileSaveButton'));
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(firestore.savedProfile, isNotNull);
      expect(firestore.savedProfile!.teachSkills, contains('Flutter'));
      expect(firestore.savedProfile!.learnSkills, contains('Guitar'));
      expect(auth.updatedDisplayName, 'Sara Ali');
    },
  );

  testWidgets(
    'AppDrawer confirms before logging out to prevent accidental tap',
    (tester) async {
      final firestore = _FakeProfileFirestoreService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            drawer: AppDrawer(firestoreService: firestore),
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => Scaffold.of(context).openDrawer(),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Log Out'),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('Log Out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log Out'));
      await tester.pumpAndSettle();

      expect(find.text('Log out of SkillSwap?'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Log out of SkillSwap?'), findsNothing);
    },
  );
}
