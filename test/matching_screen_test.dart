import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/user_session.dart';
import 'package:skill_swap/screens/matching_screen.dart';
import 'package:skill_swap/screens/student_detail_screen.dart';
import 'package:skill_swap/widgets/user_avatar.dart';

void main() {
  late StreamController<List<Student>> profiles;

  const signedInStudent = Student(
    id: 'signed-in-uid',
    name: 'Jordan Lee',
    department: 'Engineering',
    teaches: ' Python  ',
    wants: 'Figma',
    rating: 0,
    teachSkills: ['Python', 'Dart'],
    learnSkills: ['Figma', 'Machine Learning'],
    teachSkillKeys: ['python', 'dart'],
    learnSkillKeys: ['figma', 'machine learning'],
    bio: 'The current student.',
  );
  const mutualMatch = Student(
    id: 'mutual-uid',
    name: 'Jordan Lee',
    department: 'Design',
    teaches: 'FIGMA',
    wants: 'python',
    rating: 0,
    teachSkills: [' FIGMA ', 'Figma'],
    learnSkills: [' python ', 'PYTHON'],
    teachSkillKeys: ['figma'],
    learnSkillKeys: ['python'],
    bio: 'The actual mutual-match profile.',
  );
  const oneWayMatch = Student(
    id: 'one-way-uid',
    name: 'Taylor Quinn',
    department: 'Science',
    teaches: 'Figma',
    wants: 'Guitar',
    rating: 0,
    teachSkills: ['Figma'],
    learnSkills: ['Guitar'],
    teachSkillKeys: ['figma'],
    learnSkillKeys: ['guitar'],
    bio: 'Only one direction is compatible.',
  );
  const anotherMutualMatch = Student(
    id: 'another-mutual-uid',
    name: 'Taylor Quinn',
    department: 'Engineering',
    teaches: 'Figma',
    wants: 'Python',
    rating: 0,
    teachSkills: ['Figma'],
    learnSkills: ['Python'],
    teachSkillKeys: ['figma'],
    learnSkillKeys: ['python'],
    bio: 'Another eligible profile.',
  );
  const missingSkills = Student(
    id: 'missing-skills-uid',
    name: 'Morgan Gray',
    department: 'Arts',
    teaches: '',
    wants: '',
    rating: 0,
    bio: 'No listed skills.',
  );

  setUp(() {
    profiles = StreamController<List<Student>>.broadcast();
    UserSession.setAuthenticatedUser(
      uid: 'signed-in-uid',
      profile: signedInStudent,
    );
  });

  tearDown(() async {
    await profiles.close();
    UserSession.clear();
  });

  Widget app({Stream<List<Student>> Function()? streamFactory}) {
    return MaterialApp(
      home: MatchingScreen(
        profilesStreamFactory: streamFactory ?? () => profiles.stream,
      ),
      routes: {'/student-detail': (_) => const StudentDetailScreen()},
    );
  }

  Future<void> loadProfiles(WidgetTester tester, List<Student> students) async {
    await tester.pumpWidget(app());
    profiles.add(students);
    await tester.pumpAndSettle();
  }

  Finder match(String uid) => find.byKey(ValueKey('skill-match-$uid'));

  testWidgets(
    'loads profiles and excludes the current UID, not duplicate names',
    (tester) async {
      await tester.pumpWidget(app());
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      profiles.add([signedInStudent, mutualMatch]);
      await tester.pumpAndSettle();

      expect(match('signed-in-uid'), findsNothing);
      expect(match('mutual-uid'), findsOneWidget);
      expect(find.text('The current student.'), findsNothing);
      expect(find.text('The actual mutual-match profile.'), findsNothing);
    },
  );

  testWidgets(
    'requires mutual skill exchange and normalizes duplicate skills',
    (tester) async {
      await loadProfiles(tester, [signedInStudent, mutualMatch, oneWayMatch]);

      expect(match('mutual-uid'), findsOneWidget);
      expect(match('one-way-uid'), findsNothing);
      expect(find.text('You can learn: FIGMA'), findsOneWidget);
      expect(find.text('You can teach: python'), findsOneWidget);
    },
  );

  testWidgets('shows an empty state when no other profiles are available', (
    tester,
  ) async {
    await loadProfiles(tester, [signedInStudent]);

    expect(
      find.text('No other student profiles are available yet.'),
      findsOneWidget,
    );
    expect(find.byType(UserAvatar), findsNothing);
  });

  testWidgets('refreshes profiles from the empty state', (tester) async {
    var subscriptions = 0;
    await tester.pumpWidget(
      app(
        streamFactory: () {
          subscriptions++;
          return profiles.stream;
        },
      ),
    );
    profiles.add([signedInStudent]);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Refresh profiles'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(subscriptions, 2);

    profiles.add([signedInStudent, mutualMatch]);
    await tester.pumpAndSettle();
    expect(match('mutual-uid'), findsOneWidget);
  });

  testWidgets('shows no compatible matches when skills do not overlap', (
    tester,
  ) async {
    await loadProfiles(tester, [signedInStudent, oneWayMatch, missingSkills]);

    expect(find.text('No mutual skill matches found yet.'), findsOneWidget);
    expect(match('one-way-uid'), findsNothing);
    expect(match('missing-skills-uid'), findsNothing);
  });

  testWidgets('matching does not offer a direct chat before acceptance', (
    tester,
  ) async {
    await loadProfiles(tester, [signedInStudent, mutualMatch]);

    final chatButton = tester.widget<ElevatedButton>(
      find.byKey(const ValueKey('matchingChatDisabled-mutual-uid')),
    );
    expect(chatButton.onPressed, isNull);
    expect(find.text('Chat after request acceptance'), findsOneWidget);
  });

  testWidgets('matching offers a clear Send Swap Request action', (
    tester,
  ) async {
    Student? requestedPeer;
    await tester.pumpWidget(
      MaterialApp(
        home: MatchingScreen(profilesStreamFactory: () => profiles.stream),
        routes: {
          '/request': (context) {
            requestedPeer =
                ModalRoute.of(context)?.settings.arguments as Student?;
            return const Scaffold(body: Text('Request Route'));
          },
        },
      ),
    );
    profiles.add([signedInStudent, mutualMatch]);
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('matchingSendRequest-mutual-uid')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Request Route'), findsOneWidget);
    expect(requestedPeer?.id, 'mutual-uid');
  });

  testWidgets(
    'explains when the current profile lacks teaching or learning skills',
    (tester) async {
      const incompleteProfile = Student(
        id: 'signed-in-uid',
        name: 'Jordan Lee',
        department: 'Engineering',
        teaches: '',
        wants: '',
        rating: 0,
      );
      UserSession.setAuthenticatedUser(
        uid: 'signed-in-uid',
        profile: incompleteProfile,
      );

      await loadProfiles(tester, [incompleteProfile, mutualMatch]);

      expect(
        find.text('Add teaching and learning skills to find mutual matches.'),
        findsOneWidget,
      );
      expect(match('mutual-uid'), findsNothing);
    },
  );

  testWidgets('opens the actual matched student profile by UID', (
    tester,
  ) async {
    await loadProfiles(tester, [signedInStudent, mutualMatch]);

    await tester.tap(find.byType(UserAvatar).last);
    await tester.pumpAndSettle();

    expect(find.text('The actual mutual-match profile.'), findsOneWidget);
    expect(find.text('Jordan Lee'), findsOneWidget);
    expect(find.text('Design'), findsOneWidget);
  });

  testWidgets('uses a passed student only as a UID filter', (tester) async {
    const staleRequestArgument = Student(
      id: 'mutual-uid',
      name: 'Taylor Quinn',
      department: 'Stale department',
      teaches: 'Stale teaching skill',
      wants: 'Stale learning skill',
      rating: 0,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(
                      arguments: staleRequestArgument,
                    ),
                    builder: (_) => MatchingScreen(
                      profilesStreamFactory: () => profiles.stream,
                    ),
                  ),
                );
              },
              child: const Text('Open matching'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open matching'));
    await tester.pump(const Duration(milliseconds: 300));
    profiles.add([signedInStudent, mutualMatch, anotherMutualMatch]);
    await tester.pumpAndSettle();

    expect(match('mutual-uid'), findsOneWidget);
    expect(match('another-mutual-uid'), findsNothing);
    expect(find.text('Stale department'), findsNothing);
    expect(find.text('Taylor Quinn'), findsNothing);
  });

  testWidgets('shows Firestore errors and retries the profile stream', (
    tester,
  ) async {
    var subscriptions = 0;
    await tester.pumpWidget(
      app(
        streamFactory: () {
          subscriptions++;
          return profiles.stream;
        },
      ),
    );
    profiles.addError(StateError('offline'), StackTrace.current);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Could not load student profiles. Check your connection and retry.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(subscriptions, 2);

    profiles.add([signedInStudent, mutualMatch]);
    await tester.pumpAndSettle();
    expect(match('mutual-uid'), findsOneWidget);
  });
}
