import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/session_rating.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';

class _FakeAuth implements FirebaseAuth {
  _FakeAuth(this._user);

  final User? _user;

  @override
  User? get currentUser => _user;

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
  final now = DateTime.utc(2026, 3, 15, 14, 30);

  group('SessionRating model', () {
    test('round-trips the approved schema and deterministic ID', () {
      final rating = SessionRating(
        id: SessionRating.documentId('session-1', 'uid-a'),
        sessionId: 'session-1',
        requestId: 'request-1',
        reviewerUid: 'uid-a',
        revieweeUid: 'uid-b',
        rating: 5,
        comment: 'Clear explanations and great pacing.',
        createdAt: now,
      );

      final restored = SessionRating.fromFirestore(
        rating.id,
        rating.toFirestore(),
      );

      expect(restored.id, 'session-1_uid-a');
      expect(restored.sessionId, 'session-1');
      expect(restored.requestId, 'request-1');
      expect(restored.reviewerUid, 'uid-a');
      expect(restored.revieweeUid, 'uid-b');
      expect(restored.rating, 5);
      expect(restored.comment, 'Clear explanations and great pacing.');
      expect(restored.createdAt, now);
      expect(restored.isSwapRating, isFalse);
    });

    test(
      'swap rating helpers produce deterministic IDs and flag swap ratings',
      () {
        expect(SessionRating.swapSessionId('req-42'), 'swap_req-42');
        expect(
          SessionRating.swapDocumentId('req-42', 'uid-a'),
          'swap_req-42_uid-a',
        );
        final swapRating = SessionRating(
          id: SessionRating.swapDocumentId('req-42', 'uid-a'),
          sessionId: SessionRating.swapSessionId('req-42'),
          requestId: 'req-42',
          reviewerUid: 'uid-a',
          revieweeUid: 'uid-b',
          rating: 5,
          createdAt: now,
        );
        expect(swapRating.isSwapRating, isTrue);
        final restored = SessionRating.fromFirestore(
          swapRating.id,
          swapRating.toFirestore(),
        );
        expect(restored.isSwapRating, isTrue);
        expect(restored.requestId, 'req-42');
      },
    );

    test('omits optional comment when absent or empty', () {
      final rating = SessionRating(
        id: 'session-1_uid-a',
        sessionId: 'session-1',
        requestId: 'request-1',
        reviewerUid: 'uid-a',
        revieweeUid: 'uid-b',
        rating: 4,
        createdAt: now,
      );

      expect(rating.toFirestore(), isNot(contains('comment')));
      final restored = SessionRating.fromFirestore(
        rating.id,
        rating.toFirestore(),
      );
      expect(restored.comment, isNull);
    });

    test('rejects invalid star counts, self-ratings, and mismatched IDs', () {
      Map<String, dynamic> validData() => {
        'sessionId': 'session-1',
        'requestId': 'request-1',
        'reviewerUid': 'uid-a',
        'revieweeUid': 'uid-b',
        'rating': 4,
        'createdAt': Timestamp.fromDate(now),
      };

      expect(
        () => SessionRating.fromFirestore('wrong-id', validData()),
        throwsFormatException,
      );
      expect(
        () => SessionRating.fromFirestore('session-1_uid-a', {
          ...validData(),
          'revieweeUid': 'uid-a',
        }),
        throwsFormatException,
      );
      for (final badRating in [0, 6, -1, 4.5, '5']) {
        expect(
          () => SessionRating.fromFirestore('session-1_uid-a', {
            ...validData(),
            'rating': badRating,
          }),
          throwsFormatException,
        );
      }
      expect(
        () => SessionRating.fromFirestore('session-1_uid-a', {
          ...validData(),
          'comment': 'x' * 501,
        }),
        throwsFormatException,
      );
    });

    test('RatingSummary computes New or formatted average', () {
      expect(RatingSummary.fromRatings(const []).formattedAverage, 'New');
      final summary = RatingSummary.fromRatings([
        SessionRating(
          id: 's1_a',
          sessionId: 's1',
          requestId: 'r1',
          reviewerUid: 'a',
          revieweeUid: 'b',
          rating: 5,
          createdAt: now,
        ),
        SessionRating(
          id: 's2_c',
          sessionId: 's2',
          requestId: 'r2',
          reviewerUid: 'c',
          revieweeUid: 'b',
          rating: 4,
          createdAt: now,
        ),
      ]);
      expect(summary.count, 2);
      expect(summary.average, 4.5);
      expect(summary.formattedAverage, '4.5');
    });
  });

  group('SessionRating service validation', () {
    test('requires authentication before submitting or watching ratings', () {
      final service = CloudFirestoreService(
        auth: _FakeAuth(null),
        firestore: _UnusedFirestore(),
      );

      expect(
        () => service.submitSessionRating(sessionId: 'session-1', rating: 5),
        throwsStateError,
      );
      expect(
        () => service.submitSwapRating(requestId: 'request-1', rating: 5),
        throwsStateError,
      );
      expect(() => service.watchRatingsForStudent('uid-b'), throwsStateError);
      expect(() => service.watchMySubmittedRatings(), throwsStateError);
    });

    test('rejects invalid rating range, session ID, and oversized comment', () {
      final service = CloudFirestoreService(
        auth: _FakeAuth(_FakeUser('uid-a')),
        firestore: _UnusedFirestore(),
      );

      expect(
        () => service.submitSessionRating(sessionId: 'bad/id', rating: 5),
        throwsArgumentError,
      );
      expect(
        () => service.submitSessionRating(sessionId: 'session-1', rating: 0),
        throwsArgumentError,
      );
      expect(
        () => service.submitSessionRating(sessionId: 'session-1', rating: 6),
        throwsArgumentError,
      );
      expect(
        () => service.submitSessionRating(
          sessionId: 'session-1',
          rating: 5,
          comment: 'a' * 501,
        ),
        throwsArgumentError,
      );
      expect(
        () => service.submitSwapRating(requestId: 'bad/id', rating: 5),
        throwsArgumentError,
      );
      expect(
        () => service.submitSwapRating(requestId: 'request-1', rating: 0),
        throwsArgumentError,
      );
      expect(
        () => service.submitSwapRating(requestId: 'request-1', rating: 6),
        throwsArgumentError,
      );
      expect(
        () => service.submitSwapRating(
          requestId: 'request-1',
          rating: 5,
          comment: 'a' * 501,
        ),
        throwsArgumentError,
      );
    });
  });
}
