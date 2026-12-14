import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/scheduled_session.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/swap_request.dart';
import 'package:skill_swap/screens/schedule_screen.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';

class _FakeFirebaseAuth implements FirebaseAuth {
  @override
  User? get currentUser => _FakeUser('current-uid');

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

class _FakeScheduleService extends CloudFirestoreService {
  _FakeScheduleService()
    : super(auth: _FakeFirebaseAuth(), firestore: _UnusedFirestore());

  final StreamController<List<ScheduledSession>> sessions =
      StreamController<List<ScheduledSession>>.broadcast(sync: true);
  final List<String> acceptedRequestLookups = [];
  final List<String> acceptedSessionIds = [];
  final List<String> declinedSessionIds = [];
  final List<String> cancelledSessionIds = [];
  final List<Map<String, Object?>> proposals = [];
  final Set<String> committedProposalOperationIds = {};
  int watchCalls = 0;
  int _nextOperationId = 0;
  Object? requestError;
  Object? actionError;
  Object? proposalError;
  bool timeoutAfterProposalCommit = false;
  Completer<void>? proposalCompleter;
  Completer<void>? actionCompleter;
  Student? profile = const Student(
    id: 'other-uid',
    name: 'Session Partner',
    department: 'Engineering',
    teaches: 'Dart',
    wants: 'Design',
    rating: 0,
  );

  @override
  String? get currentUserUid => 'current-uid';

  @override
  Stream<List<ScheduledSession>> watchScheduledSessions() {
    watchCalls++;
    return sessions.stream;
  }

  @override
  Future<SwapRequest> getAcceptedSwapRequestForScheduling(
    String requestId,
  ) async {
    acceptedRequestLookups.add(requestId);
    final error = requestError;
    requestError = null;
    if (error != null) throw error;
    return acceptedRequest(requestId);
  }

  @override
  Future<Student?> getPublicProfile(String uid) async => profile;

  @override
  String newScheduledSessionOperationId() {
    _nextOperationId++;
    return 'operation-$_nextOperationId';
  }

  @override
  Future<String> proposeScheduledSession({
    required String requestId,
    required String operationId,
    required DateTime startsAt,
    required int durationMinutes,
    String? notes,
    String? rescheduledFromSessionId,
  }) async {
    proposals.add({
      'requestId': requestId,
      'operationId': operationId,
      'startsAt': startsAt,
      'durationMinutes': durationMinutes,
      'notes': notes,
      'rescheduledFromSessionId': rescheduledFromSessionId,
    });
    committedProposalOperationIds.add(operationId);
    final completion = proposalCompleter;
    if (completion != null) await completion.future;
    if (timeoutAfterProposalCommit) {
      timeoutAfterProposalCommit = false;
      throw TimeoutException('The response was lost after commit.');
    }
    final error = proposalError;
    proposalError = null;
    if (error != null) throw error;
    return operationId;
  }

  @override
  Future<void> acceptScheduledSession(String sessionId) async {
    acceptedSessionIds.add(sessionId);
    final completion = actionCompleter;
    if (completion != null) await completion.future;
    final error = actionError;
    actionError = null;
    if (error != null) throw error;
  }

  @override
  Future<void> declineScheduledSession(String sessionId) async {
    declinedSessionIds.add(sessionId);
    final completion = actionCompleter;
    if (completion != null) await completion.future;
    final error = actionError;
    actionError = null;
    if (error != null) throw error;
  }

  @override
  Future<void> cancelScheduledSession(String sessionId) async {
    cancelledSessionIds.add(sessionId);
    final completion = actionCompleter;
    if (completion != null) await completion.future;
    final error = actionError;
    actionError = null;
    if (error != null) throw error;
  }

  Future<void> close() => sessions.close();
}

SwapRequest acceptedRequest([String id = 'accepted-request']) {
  final now = DateTime.utc(2026, 1, 2);
  return SwapRequest(
    id: id,
    senderUid: 'current-uid',
    receiverUid: 'other-uid',
    offeredSkill: 'Dart',
    requestedSkill: 'Design',
    status: SwapRequestStatus.accepted,
    createdAt: now,
    updatedAt: now,
  );
}

ScheduledSession session({
  String id = 'session-1',
  String proposedByUid = 'other-uid',
  ScheduledSessionStatus status = ScheduledSessionStatus.pending,
  String? rescheduledFromSessionId,
  DateTime? startsAt,
}) {
  final now = DateTime.now().toUtc();
  return ScheduledSession(
    id: id,
    requestId: 'accepted-request',
    participantUids: const ['current-uid', 'other-uid'],
    proposedByUid: proposedByUid,
    startsAt: startsAt?.toUtc() ?? now.add(const Duration(days: 3)),
    durationMinutes: 60,
    notes: 'Practice together.',
    status: status,
    createdAt: now,
    updatedAt: now,
    rescheduledFromSessionId: rescheduledFromSessionId,
  );
}

void main() {
  final services = <_FakeScheduleService>[];

  _FakeScheduleService createService() {
    final service = _FakeScheduleService();
    services.add(service);
    return service;
  }

  Future<void> openScreen(
    WidgetTester tester,
    _FakeScheduleService service, {
    String? requestId,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ScheduleScreen(requestId: requestId, firestoreService: service),
      ),
    );
    await tester.pump();
  }

  Future<void> pumpUi(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  Future<void> confirmDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('confirmDialogConfirm')));
    await pumpUi(tester);
  }

  setUp(() {
    services.clear();
  });

  tearDown(() async {
    for (final service in services) {
      await service.close();
    }
  });

  testWidgets('shows loading, empty sessions, and retries stream errors', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    service.sessions.add(const []);
    await pumpUi(tester);
    expect(
      find.textContaining('No sessions yet. Open an accepted request'),
      findsOneWidget,
    );

    service.sessions.addError(StateError('offline'));
    await pumpUi(tester);
    expect(find.textContaining('Could not load sessions'), findsOneWidget);
    final callsBeforeRetry = service.watchCalls;
    await tester.tap(find.text('Retry'));
    await pumpUi(tester);
    expect(service.watchCalls, callsBeforeRetry + 1);
    service.sessions.add(const []);
    await pumpUi(tester);
    expect(
      find.textContaining('No sessions yet. Open an accepted request'),
      findsOneWidget,
    );
  });

  testWidgets('shows all session statuses and the other public participant', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    service.sessions.add([
      session(),
      session(id: 'accepted', status: ScheduledSessionStatus.accepted),
      session(id: 'declined', status: ScheduledSessionStatus.declined),
      session(id: 'cancelled', status: ScheduledSessionStatus.cancelled),
    ]);
    await pumpUi(tester);

    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Accepted'), findsOneWidget);
    expect(find.text('Declined'), findsOneWidget);
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('Session history'), findsOneWidget);
    expect(find.text('Session Partner'), findsWidgets);
    expect(find.textContaining('60 min'), findsWidgets);
  });

  testWidgets('requires an accepted request before showing proposal controls', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service, requestId: 'accepted-request');
    service.sessions.add(const []);
    await pumpUi(tester);

    expect(service.acceptedRequestLookups, ['accepted-request']);
    expect(find.text('Dart  ↔  Design'), findsOneWidget);
    expect(find.byKey(const ValueKey('proposeSessionButton')), findsOneWidget);

    service.requestError = StateError('request is pending');
    await tester.tap(find.byKey(const ValueKey('proposeSessionButton')));
    await pumpUi(tester);
    expect(find.textContaining('request is pending'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('submitSessionProposalButton')),
      findsNothing,
    );
  });

  testWidgets('sends a local-time proposal as a UTC instant', (tester) async {
    final service = createService();
    final now = DateTime.now();
    final expectedStart = DateTime(now.year, now.month, now.day + 1, 17);
    await openScreen(tester, service, requestId: 'accepted-request');
    service.sessions.add(const []);
    await pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('proposeSessionButton')));
    await pumpUi(tester);
    expect(find.byKey(const ValueKey('sessionProposalTitle')), findsOneWidget);
    expect(find.textContaining('shown in your time zone'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('sessionNotesInput')),
      'Review Flutter layouts.',
    );
    await tester.tap(find.byKey(const ValueKey('submitSessionProposalButton')));
    await pumpUi(tester);

    expect(service.proposals, hasLength(1));
    final proposal = service.proposals.single;
    expect(proposal['requestId'], 'accepted-request');
    expect(proposal['startsAt'], expectedStart.toUtc());
    expect(proposal['durationMinutes'], 60);
    expect(proposal['notes'], 'Review Flutter layouts.');
    expect(find.text('Session proposal sent.'), findsOneWidget);
  });

  testWidgets('a lost proposal response retries with one stable operation ID', (
    tester,
  ) async {
    final service = createService()..timeoutAfterProposalCommit = true;
    await openScreen(tester, service, requestId: 'accepted-request');
    service.sessions.add(const []);
    await pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('proposeSessionButton')));
    await pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('submitSessionProposalButton')));
    await pumpUi(tester);
    expect(
      find.textContaining('response was lost after commit'),
      findsOneWidget,
    );
    final firstOperationId = service.proposals.single['operationId'];

    await tester.tap(find.byKey(const ValueKey('submitSessionProposalButton')));
    await pumpUi(tester);
    expect(service.proposals, hasLength(2));
    expect(service.proposals.last['operationId'], firstOperationId);
    expect(service.committedProposalOperationIds, hasLength(1));
    expect(find.text('Session proposal sent.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('proposeSessionButton')));
    await pumpUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('sessionNotesInput')),
      'A distinct proposal.',
    );
    await tester.tap(find.byKey(const ValueKey('submitSessionProposalButton')));
    await pumpUi(tester);
    expect(service.proposals, hasLength(3));
    expect(service.proposals.last['operationId'], isNot(firstOperationId));
    expect(service.committedProposalOperationIds, hasLength(2));
  });

  testWidgets('rapid taps submit a proposal only once while pending', (
    tester,
  ) async {
    final service = createService()..proposalCompleter = Completer<void>();
    await openScreen(tester, service, requestId: 'accepted-request');
    service.sessions.add(const []);
    await pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('proposeSessionButton')));
    await pumpUi(tester);

    final submit = find.byKey(const ValueKey('submitSessionProposalButton'));
    await tester.tap(submit);
    await tester.pump();
    expect(service.proposals, hasLength(1));
    expect(tester.widget<ElevatedButton>(submit).onPressed, isNull);

    service.proposalCompleter!.complete();
    await pumpUi(tester);
    expect(service.proposals, hasLength(1));
  });

  testWidgets('only the non-proposer can accept a pending proposal', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    service.sessions.add([
      session(id: 'for-me', proposedByUid: 'other-uid'),
      session(id: 'by-me', proposedByUid: 'current-uid'),
    ]);
    await pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('session-for-me')));
    await pumpUi(tester);
    expect(find.byKey(const ValueKey('acceptSessionButton')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('acceptSessionButton')));
    await pumpUi(tester);
    expect(service.acceptedSessionIds, ['for-me']);

    await tester.tap(find.byKey(const ValueKey('session-by-me')));
    await pumpUi(tester);
    expect(find.byKey(const ValueKey('acceptSessionButton')), findsNothing);
    expect(find.byKey(const ValueKey('declineSessionButton')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('declineSessionButton')));
    await pumpUi(tester);
    expect(service.declinedSessionIds, isEmpty, reason: 'asks first');
    await confirmDialog(tester);
    expect(service.declinedSessionIds, ['by-me']);
  });

  testWidgets('accepted session can be cancelled or rescheduled', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    service.sessions.add([
      session(id: 'cancel-me', status: ScheduledSessionStatus.accepted),
      session(id: 'reschedule-me', status: ScheduledSessionStatus.accepted),
    ]);
    await pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('session-cancel-me')));
    await pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('cancelSessionButton')));
    await pumpUi(tester);
    expect(find.text('Cancel this session?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirmDialogCancel')));
    await pumpUi(tester);
    expect(service.cancelledSessionIds, isEmpty);
    await tester.tap(find.byKey(const ValueKey('cancelSessionButton')));
    await pumpUi(tester);
    await confirmDialog(tester);
    expect(service.cancelledSessionIds, ['cancel-me']);

    await tester.tap(find.byKey(const ValueKey('session-reschedule-me')));
    await pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('rescheduleSessionButton')));
    await pumpUi(tester);
    expect(find.text('Propose a new time'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('submitSessionProposalButton')));
    await pumpUi(tester);
    expect(
      service.proposals.single['rescheduledFromSessionId'],
      'reschedule-me',
    );
  });

  testWidgets('proposal errors are shown and the user can retry', (
    tester,
  ) async {
    final service = createService()
      ..proposalError = StateError('A session must start in the future.');
    await openScreen(tester, service, requestId: 'accepted-request');
    service.sessions.add(const []);
    await pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('proposeSessionButton')));
    await pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('submitSessionProposalButton')));
    await pumpUi(tester);
    expect(
      find.textContaining('A session must start in the future'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<ElevatedButton>(
            find.byKey(const ValueKey('submitSessionProposalButton')),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('accept, decline, and cancel errors can be retried', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    service.sessions.add([
      session(id: 'accept-error'),
      session(id: 'decline-error', proposedByUid: 'current-uid'),
      session(
        id: 'cancel-error',
        status: ScheduledSessionStatus.accepted,
        // Another day, so accepting above is not a double booking.
        startsAt: DateTime.now().add(const Duration(days: 5)),
      ),
    ]);
    await pumpUi(tester);

    final cases = [
      (
        id: 'accept-error',
        button: const ValueKey('acceptSessionButton'),
        attempts: service.acceptedSessionIds,
      ),
      (
        id: 'decline-error',
        button: const ValueKey('declineSessionButton'),
        attempts: service.declinedSessionIds,
      ),
      (
        id: 'cancel-error',
        button: const ValueKey('cancelSessionButton'),
        attempts: service.cancelledSessionIds,
      ),
    ];

    for (final testCase in cases) {
      await tester.tap(find.byKey(ValueKey('session-${testCase.id}')));
      await pumpUi(tester);
      final needsConfirm = testCase.id != 'accept-error';
      service.actionError = StateError('Temporary action failure.');
      await tester.tap(find.byKey(testCase.button));
      await pumpUi(tester);
      if (needsConfirm) await confirmDialog(tester);
      expect(find.textContaining('Temporary action failure.'), findsOneWidget);
      expect(testCase.attempts, hasLength(1));
      await tester.tap(find.byKey(testCase.button));
      await pumpUi(tester);
      if (needsConfirm) await confirmDialog(tester);
      expect(testCase.attempts, hasLength(2));
    }
  });

  testWidgets('rapid session action taps do not duplicate the request', (
    tester,
  ) async {
    final service = createService()..actionCompleter = Completer<void>();
    await openScreen(tester, service);
    service.sessions.add([session(id: 'rapid-accept')]);
    await pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('session-rapid-accept')));
    await pumpUi(tester);

    final accept = find.byKey(const ValueKey('acceptSessionButton'));
    await tester.tap(accept);
    await tester.pump();
    expect(service.acceptedSessionIds, ['rapid-accept']);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    service.actionCompleter!.complete();
    await pumpUi(tester);
    expect(service.acceptedSessionIds, ['rapid-accept']);
  });

  testWidgets('blocks proposing a session that overlaps another one', (
    tester,
  ) async {
    final service = createService();
    final now = DateTime.now();
    await openScreen(tester, service, requestId: 'accepted-request');
    service.sessions.add([
      session(
        status: ScheduledSessionStatus.accepted,
        startsAt: DateTime(now.year, now.month, now.day + 1, 17, 30),
      ),
    ]);
    await pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('proposeSessionButton')));
    await pumpUi(tester);

    expect(find.byKey(const ValueKey('doubleBookingWarning')), findsOneWidget);
    final submit = find.byKey(const ValueKey('submitSessionProposalButton'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await pumpUi(tester);
    expect(service.proposals, isEmpty);
  });

  testWidgets('blocks accepting a session that overlaps an accepted one', (
    tester,
  ) async {
    final service = createService();
    final start = DateTime.now().add(const Duration(days: 2));
    await openScreen(tester, service);
    service.sessions.add([
      session(id: 'new', startsAt: start),
      session(
        id: 'booked',
        status: ScheduledSessionStatus.accepted,
        startsAt: start.add(const Duration(minutes: 30)),
      ),
    ]);
    await pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('session-new')));
    await pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('acceptSessionButton')));
    await pumpUi(tester);

    expect(service.acceptedSessionIds, isEmpty);
    expect(find.textContaining('Double booking'), findsOneWidget);
  });

  testWidgets('book again proposes the same weekday and time in the future', (
    tester,
  ) async {
    final service = createService();
    final now = DateTime.now();
    final past = DateTime(now.year, now.month, now.day - 3, 14, 15);
    await openScreen(tester, service);
    service.sessions.add([
      session(
        id: 'done',
        status: ScheduledSessionStatus.accepted,
        startsAt: past,
      ),
    ]);
    await pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('session-done')));
    await pumpUi(tester);
    final again = find.byKey(const ValueKey('bookAgainButton'));
    await tester.ensureVisible(again);
    await tester.tap(again);
    await pumpUi(tester);
    final submit = find.byKey(const ValueKey('submitSessionProposalButton'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await pumpUi(tester);

    expect(service.proposals, hasLength(1));
    expect(
      service.proposals.single['startsAt'],
      DateTime(now.year, now.month, now.day + 4, 14, 15).toUtc(),
    );
  });
}
