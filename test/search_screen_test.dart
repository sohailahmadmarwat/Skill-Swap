import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/user_session.dart';
import 'package:skill_swap/screens/search_screen.dart';
import 'package:skill_swap/screens/student_detail_screen.dart';
import 'package:skill_swap/services/user_preferences.dart';
import 'package:skill_swap/utils/student_search.dart';

void main() {
  late StreamController<List<Student>> profiles;

  const signedInStudent = Student(
    id: 'signed-in-uid',
    name: 'Morgan Reed',
    department: 'Current Department',
    teaches: 'Current skill',
    wants: 'Current goal',
    rating: 0,
    bio: 'Private signed-in profile biography.',
  );
  const alex = Student(
    id: 'alex-uid',
    name: 'Jamie Park',
    department: 'Computer Science • Year 2',
    teaches: 'Python',
    wants: 'Figma',
    rating: 4.7,
    reviews: 9,
    teachSkills: ['Python', 'Dart'],
    learnSkills: ['Figma', 'UI/UX Design'],
    bio: 'Actual Jamie profile biography.',
  );
  const sameNameStudent = Student(
    id: 'same-name-uid',
    name: 'Morgan Reed',
    department: 'Music Department',
    teaches: 'Piano',
    wants: 'Python',
    rating: 0,
    teachSkills: ['Piano'],
    learnSkills: ['Python'],
    bio: 'Actual profile belonging to the other Morgan.',
  );
  const guitarist = Student(
    id: 'guitarist-uid',
    name: 'Riley Chen',
    department: 'Arts Department',
    teaches: 'Guitar',
    wants: 'Graphic Design',
    rating: 0,
    teachSkills: ['Guitar'],
    learnSkills: ['Graphic Design', 'Python'],
    bio: 'Actual Riley profile biography.',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    UserPreferences.instance.resetForTest();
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
      home: SearchScreen(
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

  Finder result(String uid) => find.byKey(ValueKey('search-result-$uid'));

  testWidgets(
    'loads real profiles, starts with an empty query, and excludes its own UID',
    (tester) async {
      await tester.pumpWidget(app());
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      profiles.add([signedInStudent, alex, sameNameStudent, guitarist]);
      await tester.pumpAndSettle();

      expect(result('alex-uid'), findsOneWidget);
      expect(result('same-name-uid'), findsOneWidget);
      expect(result('guitarist-uid'), findsOneWidget);
      expect(result('signed-in-uid'), findsNothing);
      expect(find.text('Private signed-in profile biography.'), findsNothing);
      expect(find.text('Teaches: Python, Dart'), findsOneWidget);
      expect(find.text('Wants to learn: Figma, UI/UX Design'), findsOneWidget);
    },
  );

  testWidgets('searches names case-insensitively and normalizes whitespace', (
    tester,
  ) async {
    await loadProfiles(tester, [signedInStudent, alex, guitarist]);

    await tester.enterText(
      find.byKey(const ValueKey('student-search-input')),
      '  jAmIe   pArK  ',
    );
    await tester.pump(searchDelay);

    expect(result('alex-uid'), findsOneWidget);
    expect(result('guitarist-uid'), findsNothing);
  });

  testWidgets('searches teaching skills case-insensitively', (tester) async {
    await loadProfiles(tester, [signedInStudent, alex, guitarist]);

    await tester.enterText(
      find.byKey(const ValueKey('student-search-input')),
      'dArT',
    );
    await tester.pump(searchDelay);

    expect(result('alex-uid'), findsOneWidget);
    expect(result('guitarist-uid'), findsNothing);
  });

  testWidgets('searches learning skills and departments', (tester) async {
    await loadProfiles(tester, [signedInStudent, alex, guitarist]);

    final searchInput = find.byKey(const ValueKey('student-search-input'));
    await tester.enterText(searchInput, 'fIgMa');
    await tester.pump(searchDelay);
    expect(result('alex-uid'), findsOneWidget);
    expect(result('guitarist-uid'), findsNothing);

    await tester.enterText(searchInput, 'arts department');
    await tester.pump(searchDelay);
    expect(result('guitarist-uid'), findsOneWidget);
    expect(result('alex-uid'), findsNothing);
  });

  testWidgets('filters by teaching-skill category and combines with search', (
    tester,
  ) async {
    await loadProfiles(tester, [
      signedInStudent,
      alex,
      sameNameStudent,
      guitarist,
    ]);

    await tester.tap(find.text('Coding'));
    await tester.pump();
    expect(result('alex-uid'), findsOneWidget);
    expect(result('same-name-uid'), findsNothing);
    expect(result('guitarist-uid'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('student-search-input')),
      'fIgMa',
    );
    await tester.pump(searchDelay);
    expect(result('alex-uid'), findsOneWidget);
    expect(result('same-name-uid'), findsNothing);

    await tester.tap(find.text('Music'));
    await tester.pump();
    expect(result('alex-uid'), findsNothing);
    expect(result('same-name-uid'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('student-search-input')),
      'piano',
    );
    await tester.pump(searchDelay);
    expect(result('same-name-uid'), findsOneWidget);
  });

  testWidgets('shows an empty result state and clears search filters', (
    tester,
  ) async {
    await loadProfiles(tester, [signedInStudent, alex]);

    await tester.enterText(
      find.byKey(const ValueKey('student-search-input')),
      'unknown skill',
    );
    await tester.pump(searchDelay);
    expect(find.textContaining('No students found'), findsOneWidget);
    expect(result('alex-uid'), findsNothing);

    await tester.ensureVisible(find.text('Clear search and filters'));
    await tester.pump();
    await tester.tap(find.text('Clear search and filters'));
    await tester.pump();
    expect(result('alex-uid'), findsOneWidget);
  });

  testWidgets(
    'opens the selected UID-backed profile, including same-name peers',
    (tester) async {
      await loadProfiles(tester, [signedInStudent, sameNameStudent]);

      await tester.tap(find.text('Morgan Reed'));
      await tester.pumpAndSettle();

      expect(
        find.text('Actual profile belonging to the other Morgan.'),
        findsOneWidget,
      );
      expect(find.text('Private signed-in profile biography.'), findsNothing);
      expect(find.text('Piano'), findsOneWidget);
      expect(find.text('Python'), findsOneWidget);
    },
  );

  testWidgets('keeps the Request button on its request route', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SearchScreen(profilesStreamFactory: () => profiles.stream),
        routes: {
          '/student-detail': (_) => const StudentDetailScreen(),
          '/request': (_) => const Scaffold(body: Text('Request route')),
        },
      ),
    );
    profiles.add([signedInStudent, alex]);
    await tester.pumpAndSettle();

    final request = find.byKey(const ValueKey('connect-alex-uid'));
    await tester.ensureVisible(request);
    await tester.pumpAndSettle();
    await tester.tap(request);
    await tester.pumpAndSettle();

    expect(find.text('Request route'), findsOneWidget);
    expect(find.text('Actual Jamie profile biography.'), findsNothing);
  });

  testWidgets('a screen reader can open the request form and filters', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: SearchScreen(profilesStreamFactory: () => profiles.stream),
        routes: {
          '/student-detail': (_) => const Scaffold(body: Text('Profile route')),
          '/request': (_) => const Scaffold(body: Text('Request route')),
        },
      ),
    );
    profiles.add([signedInStudent, alex]);
    await tester.pumpAndSettle();

    void tapByLabel(Pattern label) {
      final node = tester.getSemantics(find.bySemanticsLabel(label).first);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      node.owner!.performAction(node.id, SemanticsAction.tap);
    }

    tapByLabel(RegExp('^Category '));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('connect-alex-uid')));
    await tester.pumpAndSettle();
    tapByLabel(RegExp('^Send request to '));
    await tester.pumpAndSettle();
    expect(find.text('Request route'), findsOneWidget);
    expect(find.text('Profile route'), findsNothing);
    semantics.dispose();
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

    profiles.add([signedInStudent, alex]);
    await tester.pumpAndSettle();
    expect(result('alex-uid'), findsOneWidget);
  });

  testWidgets('keeps recent searches and saved filters for one-tap reuse', (
    tester,
  ) async {
    await loadProfiles(tester, [signedInStudent, alex, guitarist]);
    final input = find.byKey(const ValueKey('student-search-input'));

    await tester.enterText(input, 'Guitar');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('saveFilterButton')));
    await tester.pumpAndSettle();
    expect(UserPreferences.instance.savedFilters, hasLength(1));

    await tester.tap(find.byTooltip('Clear search and filters'));
    await tester.pumpAndSettle();
    expect(result('alex-uid'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('recentSearch-Guitar')));
    await tester.pumpAndSettle();
    expect(result('guitarist-uid'), findsOneWidget);
    expect(result('alex-uid'), findsNothing);
  });

  testWidgets('hides blocked students and shows them again when unblocked', (
    tester,
  ) async {
    await loadProfiles(tester, [signedInStudent, alex, guitarist]);
    await UserPreferences.instance.block('alex-uid');
    await tester.pumpAndSettle();
    expect(result('alex-uid'), findsNothing);
    expect(result('guitarist-uid'), findsOneWidget);

    await UserPreferences.instance.unblock('alex-uid');
    await tester.pumpAndSettle();
    expect(result('alex-uid'), findsOneWidget);
  });
}
