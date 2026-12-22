import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/scheduled_session.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';

class _FakeFirebaseAuth implements FirebaseAuth {
  _FakeFirebaseAuth(this.currentUser);

  @override
  final User? currentUser;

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

void main() {
  final createdAt = DateTime.utc(2026, 1, 2, 3, 4);
  final startsAt = DateTime.utc(2026, 1, 5, 9);
  final updatedAt = DateTime.utc(2026, 1, 3, 4, 5);

  Map<String, dynamic> sessionData({
    Map<String, dynamic> overrides = const {},
  }) => {
    'requestId': 'request-id',
    'participantUids': ['student-a', 'student-b'],
    'proposedByUid': 'student-a',
    'startsAt': Timestamp.fromDate(startsAt),
    'durationMinutes': 60,
    'notes': 'Practice Flutter layouts.',
    'rescheduledFromSessionId': 'previous-session',
    'status': 'pending',
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
    ...overrides,
  };

  test('scheduled session model round-trips the Firestore schema', () {
    final session = ScheduledSession.fromFirestore('session-id', sessionData());

    expect(session.id, 'session-id');
    expect(session.requestId, 'request-id');
    expect(session.participantUids, ['student-a', 'student-b']);
    expect(session.proposedByUid, 'student-a');
    expect(session.startsAt, startsAt);
    expect(session.durationMinutes, 60);
    expect(session.notes, 'Practice Flutter layouts.');
    expect(session.status, ScheduledSessionStatus.pending);
    expect(session.rescheduledFromSessionId, 'previous-session');
    expect(session.createdAt, createdAt);
    expect(session.updatedAt, updatedAt);
    expect(session.toFirestore(), sessionData());
  });

  test('a pending proposal expires once its start time passes', () {
    final pending = ScheduledSession.fromFirestore('session-id', sessionData());
    final before = startsAt.subtract(const Duration(minutes: 1));
    final after = startsAt.add(const Duration(minutes: 1));

    expect(pending.isExpiredAt(before), isFalse);
    expect(pending.isOpenProposalAt(before), isTrue);
    expect(pending.isExpiredAt(after), isTrue);
    expect(pending.isOpenProposalAt(after), isFalse);

    final accepted = ScheduledSession.fromFirestore(
      'session-id',
      sessionData(overrides: {'status': 'accepted'}),
    );
    expect(accepted.isExpiredAt(after), isFalse);
  });

  test('scheduled session model rejects malformed or unsafe data', () {
    final invalidOverrides = [
      {
        'participantUids': ['student-a'],
      },
      {
        'participantUids': ['student-a', 'student-a'],
      },
      {'proposedByUid': 'outsider'},
      {'startsAt': 'tomorrow'},
      {'durationMinutes': 0},
      {'durationMinutes': 241},
      {'status': 'completed'},
      {'notes': 'x' * (ScheduledSession.maxNotesLength + 1)},
      {'rescheduledFromSessionId': '../other'},
    ];

    for (final overrides in invalidOverrides) {
      expect(
        () => ScheduledSession.fromFirestore(
          'session-id',
          sessionData(overrides: overrides),
        ),
        throwsFormatException,
      );
    }

    expect(
      () => ScheduledSession.fromFirestore('previous-session', sessionData()),
      throwsFormatException,
    );
  });

  test('scheduling service requires authentication', () async {
    final service = CloudFirestoreService(
      auth: _FakeFirebaseAuth(null),
      firestore: _UnusedFirestore(),
    );

    expect(() => service.watchScheduledSessions(), throwsStateError);
    await expectLater(
      service.getAcceptedSwapRequestForScheduling('request-id'),
      throwsStateError,
    );
    await expectLater(
      service.proposeScheduledSession(
        requestId: 'request-id',
        operationId: 'test-operation-id',
        startsAt: DateTime.now().add(const Duration(days: 1)),
        durationMinutes: 60,
      ),
      throwsStateError,
    );
    await expectLater(
      service.acceptScheduledSession('session-id'),
      throwsStateError,
    );
    await expectLater(
      service.declineScheduledSession('session-id'),
      throwsStateError,
    );
    await expectLater(
      service.cancelScheduledSession('session-id'),
      throwsStateError,
    );
  });

  test(
    'scheduling service rejects invalid proposals before Firestore access',
    () async {
      final service = CloudFirestoreService(
        auth: _FakeFirebaseAuth(_FakeUser('student-a')),
        firestore: _UnusedFirestore(),
      );

      final futureStart = DateTime.now().add(const Duration(days: 1));
      await expectLater(
        service.proposeScheduledSession(
          requestId: '',
          operationId: 'test-operation-id',
          startsAt: futureStart,
          durationMinutes: 60,
        ),
        throwsArgumentError,
      );
      await expectLater(
        service.proposeScheduledSession(
          requestId: 'request-id',
          operationId: 'test-operation-id',
          startsAt: DateTime.now().subtract(const Duration(minutes: 1)),
          durationMinutes: 60,
        ),
        throwsArgumentError,
      );
      for (final duration in [
        ScheduledSession.minDurationMinutes - 1,
        ScheduledSession.maxDurationMinutes + 1,
      ]) {
        await expectLater(
          service.proposeScheduledSession(
            requestId: 'request-id',
            operationId: 'test-operation-id',
            startsAt: futureStart,
            durationMinutes: duration,
          ),
          throwsArgumentError,
        );
      }
      await expectLater(
        service.proposeScheduledSession(
          requestId: 'request-id',
          operationId: 'test-operation-id',
          startsAt: futureStart,
          durationMinutes: 60,
          notes: 'x' * (ScheduledSession.maxNotesLength + 1),
        ),
        throwsArgumentError,
      );
      await expectLater(
        service.proposeScheduledSession(
          requestId: 'request-id',
          operationId: 'test-operation-id',
          startsAt: futureStart,
          durationMinutes: 60,
          rescheduledFromSessionId: '../invalid',
        ),
        throwsArgumentError,
      );
      await expectLater(
        service.proposeScheduledSession(
          requestId: 'request-id',
          operationId: '../invalid',
          startsAt: futureStart,
          durationMinutes: 60,
        ),
        throwsArgumentError,
      );
      await expectLater(
        service.acceptScheduledSession('/invalid'),
        throwsArgumentError,
      );
    },
  );
}
