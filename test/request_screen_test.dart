import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/user_session.dart';
import 'package:skill_swap/screens/request_screen.dart';
import 'package:skill_swap/screens/student_detail_screen.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';

class _FakeFirebaseAuth implements FirebaseAuth {
  @override
  User? get currentUser => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRequestService extends CloudFirestoreService {
  _FakeRequestService()
    : super(auth: _FakeFirebaseAuth(), firestore: _UnusedFirestore());

  int calls = 0;
  String? sentReceiverUid;
  String? sentOfferedSkill;
  String? sentRequestedSkill;
  String? sentMessage;
  Object? nextError;
  Completer<String>? pendingCompletion;

  @override
  Future<String> createSwapRequest({
    required String receiverUid,
    required String offeredSkill,
    required String requestedSkill,
    String? message,
  }) async {
    calls++;
    sentReceiverUid = receiverUid;
    sentOfferedSkill = offeredSkill;
    sentRequestedSkill = requestedSkill;
    sentMessage = message;

    final error = nextError;
    nextError = null;
    if (error != null) throw error;

    final completion = pendingCompletion;
    if (completion != null) return completion.future;
    return 'request-id';
  }
}

const sender = Student(
  id: 'sender-uid',
  name: 'Current Student',
  department: 'CS',
  teaches: 'Dart',
  wants: 'Design',
  rating: 0,
  teachSkills: ['Dart', 'Python'],
  learnSkills: ['Design', 'Guitar'],
  teachSkillKeys: ['dart', 'python'],
  learnSkillKeys: ['design', 'guitar'],
);

const receiver = Student(
  id: 'receiver-uid',
  name: 'Selected Student',
  department: 'SE',
  teaches: 'Design',
  wants: 'Dart',
  rating: 0,
  teachSkills: ['Design', 'Guitar', 'Photography'],
  learnSkills: ['Dart', 'Python'],
  teachSkillKeys: ['design', 'guitar', 'photography'],
  learnSkillKeys: ['dart', 'python'],
  bio: 'Selected profile biography.',
);

const noMatchReceiver = Student(
  id: 'other-uid',
  name: 'Other Student',
  department: 'IT',
  teaches: 'Photography',
  wants: 'Guitar',
  rating: 0,
  teachSkills: ['Photography'],
  learnSkills: ['Guitar'],
  teachSkillKeys: ['photography'],
  learnSkillKeys: ['guitar'],
);

const keylessReceiver = Student(
  id: 'keyless-uid',
  name: 'Legacy Student',
  department: 'CS',
  teaches: 'Design',
  wants: 'Dart',
  rating: 0,
  teachSkills: ['Design'],
  learnSkills: ['Dart'],
);

void main() {
  setUp(() {
    UserSession.setAuthenticatedUser(uid: sender.id!, profile: sender);
  });

  tearDown(UserSession.clear);

  Widget appWithRequestRoute(
    _FakeRequestService service, {
    Student? selectedStudent,
    bool openStudentDetail = false,
  }) {
    return MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.pushNamed(
              context,
              openStudentDetail ? '/student-detail' : '/request',
              arguments: selectedStudent,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
      routes: {
        '/request': (_) => RequestScreen(firestoreService: service),
        '/student-detail': (_) => const StudentDetailScreen(),
      },
      onGenerateRoute: openStudentDetail
          ? (settings) {
              if (settings.name == '/request') {
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => RequestScreen(firestoreService: service),
                );
              }
              return null;
            }
          : null,
    );
  }

  Future<void> openRequest(
    WidgetTester tester,
    _FakeRequestService service, {
    Student? selectedStudent,
  }) async {
    await tester.pumpWidget(
      appWithRequestRoute(service, selectedStudent: selectedStudent),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('uses the selected profile and mutual skill choices', (
    tester,
  ) async {
    final service = _FakeRequestService();
    await openRequest(tester, service, selectedStudent: receiver);

    expect(find.text('Selected Student'), findsOneWidget);
    expect(find.text('Selected profile biography.'), findsNothing);
    expect(find.byKey(const ValueKey('noCompatibleSkills')), findsNothing);

    final offeredDropdown = tester.widget<DropdownButton<String>>(
      find.byKey(const ValueKey('offeredSkillDropdown')),
    );
    final requestedDropdown = tester.widget<DropdownButton<String>>(
      find.byKey(const ValueKey('requestedSkillDropdown')),
    );
    expect(offeredDropdown.value, 'Dart');
    expect(offeredDropdown.items!.map((item) => item.value), [
      'Dart',
      'Python',
    ]);
    expect(requestedDropdown.value, 'Design');
    expect(requestedDropdown.items!.map((item) => item.value), [
      'Design',
      'Guitar',
    ]);
  });

  testWidgets('does not submit when profiles have no mutual skill exchange', (
    tester,
  ) async {
    final service = _FakeRequestService();
    await openRequest(tester, service, selectedStudent: noMatchReceiver);

    expect(find.byKey(const ValueKey('noCompatibleSkills')), findsOneWidget);
    final button = tester.widget<ElevatedButton>(
      find.byKey(const ValueKey('sendSwapRequestButton')),
    );
    expect(button.onPressed, isNull);
    expect(service.calls, 0);
  });

  testWidgets('asks legacy profile owner to save before matching', (
    tester,
  ) async {
    final service = _FakeRequestService();
    await openRequest(tester, service, selectedStudent: keylessReceiver);

    expect(
      find.text(
        'Skill matching is being refreshed. The profile owner must save their profile before a request can be sent.',
      ),
      findsOneWidget,
    );
    expect(service.calls, 0);
  });

  testWidgets('submits the selected UID, skills, and optional message', (
    tester,
  ) async {
    final service = _FakeRequestService();
    await openRequest(tester, service, selectedStudent: receiver);

    await tester.enterText(
      find.byType(TextField),
      'I would enjoy exchanging skills.',
    );
    await tester.tap(find.byKey(const ValueKey('offeredSkillDropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Python').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('requestedSkillDropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guitar').last);
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('sendSwapRequestButton'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(service.sentReceiverUid, receiver.id);
    expect(service.sentOfferedSkill, 'Python');
    expect(service.sentRequestedSkill, 'Guitar');
    expect(service.sentMessage, 'I would enjoy exchanging skills.');
    expect(find.text('Request Sent ✓'), findsOneWidget);
    expect(find.byKey(const ValueKey('requestSuccessMessage')), findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(
            find.byKey(const ValueKey('sendSwapRequestButton')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('shows submitting state and ignores repeated taps', (
    tester,
  ) async {
    final service = _FakeRequestService()
      ..pendingCompletion = Completer<String>();
    await openRequest(tester, service, selectedStudent: receiver);

    final button = find.byKey(const ValueKey('sendSwapRequestButton'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
    expect(find.text('Sending...'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(button).onPressed, isNull);

    await tester.tap(button, warnIfMissed: false);
    await tester.pump();
    expect(service.calls, 1);

    service.pendingCompletion!.complete('request-id');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('requestSuccessMessage')), findsOneWidget);
  });

  testWidgets('shows backend error and retries the same form', (tester) async {
    final service = _FakeRequestService()
      ..nextError = StateError('Temporary network error');
    await openRequest(tester, service, selectedStudent: receiver);

    final button = find.byKey(const ValueKey('sendSwapRequestButton'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.textContaining('Temporary network error'), findsOneWidget);
    expect(find.text('Retry Request'), findsOneWidget);

    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(service.calls, 2);
    expect(find.byKey(const ValueKey('requestSuccessMessage')), findsOneWidget);
  });

  testWidgets('shows an unavailable state when no student was selected', (
    tester,
  ) async {
    final service = _FakeRequestService();
    await openRequest(tester, service);

    expect(
      find.text(
        'Select a student from Search or a profile to start a request.',
      ),
      findsOneWidget,
    );
    expect(find.text('Sara Ahmed'), findsNothing);
    expect(service.calls, 0);
  });

  testWidgets(
    'Student Detail opens the request form for its selected profile',
    (tester) async {
      final service = _FakeRequestService();
      await tester.pumpWidget(
        appWithRequestRoute(
          service,
          selectedStudent: receiver,
          openStudentDetail: true,
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Send Request'));
      await tester.tap(find.text('Send Request'));
      await tester.pumpAndSettle();

      expect(find.text('Selected Student'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('offeredSkillDropdown')),
        findsOneWidget,
      );
      expect(service.calls, 0);
    },
  );
}
