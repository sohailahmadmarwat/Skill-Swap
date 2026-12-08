import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/user_session.dart';
import 'package:skill_swap/screens/home_screen.dart';
import 'package:skill_swap/screens/student_detail_screen.dart';
import 'package:skill_swap/widgets/student_card.dart';

void main() {
  late StreamController<List<Student>> profiles;

  const currentUser = Student(
    id: 'current-uid',
    name: 'Taylor Quinn',
    department: 'Current Department',
    teaches: 'Current Skill',
    wants: 'Current Learning Goal',
    rating: 0,
    bio: 'Current user private biography.',
  );
  const discoveredStudent = Student(
    id: 'peer-uid',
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

  setUp(() {
    profiles = StreamController<List<Student>>.broadcast();
    UserSession.setAuthenticatedUser(uid: 'current-uid', profile: currentUser);
  });

  tearDown(() async {
    await profiles.close();
    UserSession.clear();
  });

  testWidgets(
    'streams real profiles, excludes the current UID, and opens the selected profile',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(profilesStreamFactory: () => profiles.stream),
          routes: {'/student-detail': (_) => const StudentDetailScreen()},
        ),
      );

      profiles.add([currentUser]);
      await tester.pumpAndSettle();
      expect(find.byType(StudentCard), findsNothing);

      profiles.add([currentUser, discoveredStudent]);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(StudentCard),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(StudentCard), findsOneWidget);
      expect(find.text('Current user private biography.'), findsNothing);

      await tester.tap(find.byType(StudentCard));
      await tester.pumpAndSettle();

      expect(find.text('The discovered student biography.'), findsOneWidget);
      expect(find.text('Computer Science • Year 3'), findsOneWidget);
      expect(find.text('Python'), findsOneWidget);
      expect(find.text('Dart'), findsOneWidget);
      expect(find.text('Figma'), findsOneWidget);
      expect(find.text('Current user private biography.'), findsNothing);
    },
  );

  testWidgets('shows a useful error and retry reconnects to profile updates', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          profilesStreamFactory: () {
            attempts++;
            return profiles.stream;
          },
        ),
        routes: {'/student-detail': (_) => const StudentDetailScreen()},
      ),
    );

    profiles.addError(StateError('offline'), StackTrace.current);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(
        'Could not load student profiles. Check your connection and retry.',
      ),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text(
        'Could not load student profiles. Check your connection and retry.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Retry'), findsNothing);
    expect(attempts, 2);
    profiles.add([currentUser, discoveredStudent]);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(StudentCard),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.byType(StudentCard), findsOneWidget);
  });
}
