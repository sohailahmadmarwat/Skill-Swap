import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/scheduled_session.dart';
import 'package:skill_swap/models/session_rating.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/swap_request.dart';
import 'package:skill_swap/models/user_session.dart';
import 'package:skill_swap/screens/rating_screen.dart';
import 'package:skill_swap/services/app_activity.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';
import 'package:skill_swap/widgets/app_drawer.dart';
import 'package:skill_swap/widgets/student_card.dart';

class _FakeAuth implements FirebaseAuth {
  @override
  User? get currentUser => _FakeUser('uid-a');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUser implements User {
  _FakeUser(this.uid);

  @override
  final String uid;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRatingService extends CloudFirestoreService {
  _FakeRatingService()
    : super(auth: _FakeAuth(), firestore: _UnusedFirestore());

  SessionRating? existingRating;
  Object? nextSubmitError;
  final List<Map<String, Object?>> submissions = [];
  final List<Map<String, Object?>> swapSubmissions = [];
  Student? peerProfile;

  @override
  String? get currentUserUid => 'uid-a';

  @override
  Future<Student?> getPublicProfile(String uid) async => peerProfile;

  @override
  Future<SessionRating?> getSessionRating({
    required String sessionId,
    String? reviewerUid,
  }) async => existingRating;

  @override
  Future<String> submitSessionRating({
    required String sessionId,
    required int rating,
    String? comment,
  }) async {
    submissions.add({
      'sessionId': sessionId,
      'rating': rating,
      'comment': comment,
    });
    final err = nextSubmitError;
    nextSubmitError = null;
    if (err != null) throw err;
    return '${sessionId}_uid-a';
  }

  @override
  Future<String> submitSwapRating({
    required String requestId,
    required int rating,
    String? comment,
  }) async {
    swapSubmissions.add({
      'requestId': requestId,
      'rating': rating,
      'comment': comment,
    });
    final err = nextSubmitError;
    nextSubmitError = null;
    if (err != null) throw err;
    return SessionRating.swapDocumentId(requestId, 'uid-a');
  }
}

void main() {
  const me = Student(
    id: 'uid-a',
    name: 'Alex Student',
    department: 'CS',
    teaches: 'Dart',
    wants: 'Figma',
    rating: 0,
  );
  const peer = Student(
    id: 'uid-b',
    name: 'Sam Partner',
    department: 'SE',
    teaches: 'Figma',
    wants: 'Dart',
    rating: 0,
  );

  ScheduledSession makeSession({required DateTime startsAt}) {
    final created = startsAt.subtract(const Duration(days: 1));
    return ScheduledSession(
      id: 'session-1',
      requestId: 'request-1',
      participantUids: const ['uid-a', 'uid-b'],
      proposedByUid: 'uid-a',
      startsAt: startsAt,
      durationMinutes: 60,
      status: ScheduledSessionStatus.accepted,
      createdAt: created,
      updatedAt: created,
    );
  }

  SwapRequest makeSwapRequest({
    String id = 'request-1',
    SwapRequestStatus status = SwapRequestStatus.accepted,
  }) {
    final now = DateTime.utc(2026, 3, 15);
    return SwapRequest(
      id: id,
      senderUid: 'uid-a',
      receiverUid: 'uid-b',
      offeredSkill: 'Dart',
      requestedSkill: 'Figma',
      status: status,
      createdAt: now,
      updatedAt: now,
    );
  }

  setUp(() {
    AppActivity.instance.reset('uid-a');
    UserSession.setAuthenticatedUser(uid: 'uid-a', profile: me);
  });

  tearDown(() {
    AppActivity.instance.reset(null);
    UserSession.clear();
  });

  testWidgets('shows guided empty state when opened without a session', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const RatingScreen(),
        routes: {
          '/schedule': (_) => const Scaffold(body: Text('My Sessions Route')),
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rate After a Completed Session'), findsOneWidget);
    expect(find.text('Sara Ahmed'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ratingGoToSessionsButton')));
    await tester.pumpAndSettle();
    expect(find.text('My Sessions Route'), findsOneWidget);
  });

  testWidgets('submits persisted rating for a completed accepted session', (
    tester,
  ) async {
    final service = _FakeRatingService();
    final completedSession = makeSession(
      startsAt: DateTime.now().toUtc().subtract(const Duration(hours: 3)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RatingScreen(
          args: RatingScreenArgs(session: completedSession, peer: peer),
          firestoreService: service,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ratingStar-4')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('ratingCommentInput')),
      'Very helpful Figma walkthrough!',
    );
    final submitButton = find.byKey(const ValueKey('submitRatingButton'));
    await tester.ensureVisible(submitButton);
    await tester.pumpAndSettle();
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(service.submissions, [
      {
        'sessionId': 'session-1',
        'rating': 4,
        'comment': 'Very helpful Figma walkthrough!',
      },
    ]);
  });

  testWidgets('blocks submission for a future incomplete session', (
    tester,
  ) async {
    final service = _FakeRatingService();
    final upcomingSession = makeSession(
      startsAt: DateTime.now().toUtc().add(const Duration(days: 2)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RatingScreen(
          args: RatingScreenArgs(session: upcomingSession, peer: peer),
          firestoreService: service,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('ratingNotCompletedMessage')),
      findsOneWidget,
    );
    final button = tester.widget<ElevatedButton>(
      find.byKey(const ValueKey('submitRatingButton')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('shows read-only state when session was already rated', (
    tester,
  ) async {
    final service = _FakeRatingService()
      ..existingRating = SessionRating(
        id: 'session-1_uid-a',
        sessionId: 'session-1',
        requestId: 'request-1',
        reviewerUid: 'uid-a',
        revieweeUid: 'uid-b',
        rating: 5,
        comment: 'Great mentor!',
        createdAt: DateTime.utc(2026, 3, 15),
      );
    final completedSession = makeSession(
      startsAt: DateTime.now().toUtc().subtract(const Duration(hours: 3)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RatingScreen(
          args: RatingScreenArgs(session: completedSession, peer: peer),
          firestoreService: service,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('alreadyRatedBanner')), findsOneWidget);
    expect(find.byKey(const ValueKey('submitRatingButton')), findsNothing);
    expect(find.textContaining('You rated this session 5/5'), findsOneWidget);
  });

  testWidgets('submits persisted rating directly for an accepted swap', (
    tester,
  ) async {
    final service = _FakeRatingService();
    final swap = makeSwapRequest();

    await tester.pumpWidget(
      MaterialApp(
        home: RatingScreen(
          args: RatingScreenArgs(swapRequest: swap, peer: peer),
          firestoreService: service,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rate Your Swap'), findsOneWidget);
    expect(find.text('Dart  ↔  Figma'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ratingStar-5')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('ratingCommentInput')),
      'Great partner!',
    );
    final submitButton = find.byKey(const ValueKey('submitRatingButton'));
    await tester.ensureVisible(submitButton);
    await tester.pumpAndSettle();
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(service.swapSubmissions, [
      {'requestId': 'request-1', 'rating': 5, 'comment': 'Great partner!'},
    ]);
  });

  testWidgets('blocks swap rating submission when request is still pending', (
    tester,
  ) async {
    final service = _FakeRatingService();
    final pendingSwap = makeSwapRequest(status: SwapRequestStatus.pending);

    await tester.pumpWidget(
      MaterialApp(
        home: RatingScreen(
          args: RatingScreenArgs(swapRequest: pendingSwap, peer: peer),
          firestoreService: service,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('ratingNotCompletedMessage')),
      findsOneWidget,
    );
    final button = tester.widget<ElevatedButton>(
      find.byKey(const ValueKey('submitRatingButton')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets(
    'Ratings Hub lists accepted swaps to rate and updates after rating',
    (tester) async {
      final service = _FakeRatingService()..peerProfile = peer;
      final swap = makeSwapRequest();
      AppActivity.instance.update(outgoing: [swap]);

      await tester.pumpWidget(
        MaterialApp(
          home: RatingScreen(firestoreService: service),
          routes: {
            '/rating': (context) => RatingScreen(
              args:
                  ModalRoute.of(context)?.settings.arguments
                      as RatingScreenArgs?,
              firestoreService: service,
            ),
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ready to Rate (1)'), findsOneWidget);
      expect(find.text('Sam Partner'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ratingHubRate-swap_request-1')),
        findsOneWidget,
      );

      AppActivity.instance.update(
        ratings: [
          SessionRating(
            id: SessionRating.swapDocumentId('request-1', 'uid-a'),
            sessionId: SessionRating.swapSessionId('request-1'),
            requestId: 'request-1',
            reviewerUid: 'uid-a',
            revieweeUid: 'uid-b',
            rating: 5,
            createdAt: DateTime.utc(2026, 3, 15),
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text('Submitted Ratings (1)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ratingHubView-swap_request-1')),
        findsOneWidget,
      );
    },
  );

  testWidgets('StudentCard shows live persisted ratings from AppActivity', (
    tester,
  ) async {
    AppActivity.instance.update(
      ratings: [
        SessionRating(
          id: SessionRating.swapDocumentId('r1', 'uid-a'),
          sessionId: SessionRating.swapSessionId('r1'),
          requestId: 'r1',
          reviewerUid: 'uid-a',
          revieweeUid: 'uid-b',
          rating: 5,
          createdAt: DateTime.utc(2026, 3, 15),
        ),
        SessionRating(
          id: SessionRating.swapDocumentId('r2', 'uid-c'),
          sessionId: SessionRating.swapSessionId('r2'),
          requestId: 'r2',
          reviewerUid: 'uid-c',
          revieweeUid: 'uid-b',
          rating: 4,
          createdAt: DateTime.utc(2026, 3, 16),
        ),
      ],
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: StudentCard(student: peer)),
      ),
    );
    await tester.pump();

    expect(find.text('4.5 (2)'), findsOneWidget);
  });

  testWidgets('AppDrawer exposes Ratings navigation item', (tester) async {
    // A tall phone, so the whole menu fits above the footer.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final service = _FakeRatingService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AppDrawer(firestoreService: service)),
        routes: {
          '/rating': (_) => const Scaffold(body: Text('Ratings Hub Route')),
        },
      ),
    );
    await tester.pumpAndSettle();

    final item = find.byKey(const ValueKey('drawerRatingsItem'));
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(find.text('Ratings Hub Route'), findsOneWidget);
  });
}
