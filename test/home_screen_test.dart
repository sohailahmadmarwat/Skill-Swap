import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/theme/colors.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/swap_request.dart';
import 'package:skill_swap/models/user_session.dart';
import 'package:skill_swap/screens/home_screen.dart';
import 'package:skill_swap/screens/student_detail_screen.dart';
import 'package:skill_swap/services/app_activity.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';
import 'package:skill_swap/utils/student_search.dart';
import 'package:skill_swap/widgets/app_bottom_nav.dart';
import 'package:skill_swap/widgets/student_card.dart';

const _me = Student(
  id: 'current-uid',
  name: 'Taylor Quinn',
  department: 'Current Department',
  teaches: 'Current Skill',
  wants: 'Current Learning Goal',
  teachSkills: ['Current Skill'],
  learnSkills: ['Current Learning Goal'],
  rating: 0,
  bio: 'Current user private biography.',
);
const _peer = Student(
  id: 'peer-uid',
  // The same name, so only the user ID can tell them apart.
  name: 'Taylor Quinn',
  department: 'Computer Science • Year 3',
  teaches: 'Python',
  wants: 'Figma',
  teachSkills: ['Python', 'Dart'],
  learnSkills: ['Figma'],
  teachSkillKeys: ['python', 'dart'],
  learnSkillKeys: ['figma'],
  rating: 0,
  bio: 'The discovered student biography.',
);
const _pianist = Student(
  id: 'pianist-uid',
  name: 'Noor',
  department: 'Arts',
  teaches: 'Piano',
  wants: 'Python',
  teachSkills: ['Piano'],
  learnSkills: ['Python'],
  rating: 0,
);

class _FakeService extends Fake implements CloudFirestoreService {
  List<Student> students = const [_me, _peer, _pianist];
  int pages = 0;
  Object? error;

  @override
  Future<List<Student>> getStudentPage({Student? after}) async {
    pages++;
    final problem = error;
    error = null;
    if (problem != null) throw problem;
    return students;
  }

  @override
  Future<List<Student>> getAllStudents({bool refresh = false}) async =>
      students;

  @override
  Future<bool> isCurrentUserAdmin() async => false;
}

SwapRequest _request(String from, String to, SwapRequestStatus status) =>
    SwapRequest(
      id: 'request',
      senderUid: from,
      receiverUid: to,
      offeredSkill: 'Dart',
      requestedSkill: 'Figma',
      status: status,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  late _FakeService service;
  final activity = AppActivity.instance;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _FakeService();
    UserSession.setAuthenticatedUser(uid: 'current-uid', profile: _me);
    activity.reset('current-uid');
  });

  tearDown(() {
    UserSession.clear();
    activity.reset(null);
  });

  Future<void> openHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(firestoreService: service),
        routes: {'/student-detail': (_) => const StudentDetailScreen()},
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder card(String uid) =>
      find.byWidgetPredicate((w) => w is StudentCard && w.student.id == uid);

  testWidgets('lists each other student once and opens the right profile', (
    tester,
  ) async {
    await openHome(tester);
    expect(find.text('Students to Discover'), findsOneWidget);
    expect(card('current-uid'), findsNothing);
    expect(card('peer-uid'), findsOneWidget);
    expect(service.pages, 1);

    await tester.tap(
      find.descendant(
        of: card('peer-uid'),
        matching: find.text('Taylor Quinn'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The discovered student biography.'), findsOneWidget);
    expect(find.text('Current user private biography.'), findsNothing);
    // Someone else's profile is not a tab.
    expect(find.byType(AppBottomNav), findsNothing);
  });

  testWidgets('my profile keeps the tab bar with Profile selected', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: StudentDetailScreen(isMyProfile: true)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Current user private biography.'), findsOneWidget);
    final nav = tester.widget<BottomNavigationBar>(
      find.byType(BottomNavigationBar),
    );
    expect(nav.currentIndex, 3);
    for (final tab in ['Home', 'Search', 'Messages', 'Profile']) {
      expect(find.text(tab), findsWidgets);
    }
  });

  testWidgets('explains a failed load and retries it', (tester) async {
    service.error = StateError('offline');
    await openHome(tester);
    expect(find.byType(StudentCard), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(card('peer-uid'), findsOneWidget);
  });

  testWidgets('searching hides the rest of Home and back restores it', (
    tester,
  ) async {
    await openHome(tester);
    final requests = find.byKey(const ValueKey('homeQuickActionRequests'));
    expect(requests, findsOneWidget);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(requests, findsNothing);
    expect(find.text('Students to Discover'), findsNothing);

    await tester.enterText(find.byType(TextField), 'pIaNo');
    await tester.pump(const Duration(milliseconds: 100));
    expect(card('pianist-uid'), findsNothing);
    await tester.pump(searchDelay);
    expect(card('pianist-uid'), findsOneWidget);
    expect(card('peer-uid'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nobody');
    await tester.pump(searchDelay);
    expect(find.text('No students found'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(requests, findsOneWidget);
    expect(card('peer-uid'), findsOneWidget);
  });

  testWidgets('the button follows the request between two students', (
    tester,
  ) async {
    await openHome(tester);
    Finder button(String label) =>
        find.descendant(of: card('peer-uid'), matching: find.text(label));
    expect(button('Connect'), findsOneWidget);

    activity.update(
      outgoing: [
        _request('current-uid', 'peer-uid', SwapRequestStatus.pending),
      ],
    );
    await tester.pump();
    expect(button('Pending'), findsOneWidget);

    activity.update(
      outgoing: const [],
      incoming: [
        _request('peer-uid', 'current-uid', SwapRequestStatus.pending),
      ],
    );
    await tester.pump();
    expect(button('Respond'), findsOneWidget);
    expect(activity.pendingRequests, 1);

    activity.update(
      incoming: [
        _request('peer-uid', 'current-uid', SwapRequestStatus.accepted),
      ],
    );
    await tester.pump();
    expect(button('Message'), findsOneWidget);
    expect(activity.pendingRequests, 0);

    // After a refusal both can ask again.
    activity.update(
      incoming: [
        _request('peer-uid', 'current-uid', SwapRequestStatus.rejected),
      ],
    );
    await tester.pump();
    expect(button('Connect'), findsOneWidget);
  });

  testWidgets('the header button changes the theme', (tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => ThemeController.instance.value = ThemeMode.system);
    await openHome(tester);
    await tester.tap(find.byKey(const ValueKey('homeThemeButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('themeOption-dark')));
    await tester.pumpAndSettle();
    expect(ThemeController.instance.value, ThemeMode.dark);
    final saved = await SharedPreferences.getInstance();
    expect(saved.getString('skillswap.themeMode'), 'dark');

    await tester.tap(find.byKey(const ValueKey('homeThemeButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('themeOption-light')));
    await tester.pumpAndSettle();
    expect(AppColors.isDark, isFalse);
  });

  testWidgets('Connect and the letter in a photo are white on teal', (
    tester,
  ) async {
    ThemeController.instance.value = ThemeMode.light;
    addTearDown(() => ThemeController.instance.value = ThemeMode.system);
    await openHome(tester);
    final letter = tester.widget<Text>(
      find.descendant(of: card('peer-uid'), matching: find.text('T')),
    );
    expect(letter.style!.color, AppColors.onPrimary);
    final button = tester.widget<OutlinedButton>(
      find.descendant(
        of: card('peer-uid'),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      ),
    );
    expect(button.style!.foregroundColor!.resolve({}), AppColors.onPrimary);
  });
}
