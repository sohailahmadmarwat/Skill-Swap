import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/swap_request.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';

class _FakeFirebaseAuth implements FirebaseAuth {
  _FakeFirebaseAuth(this.currentUser);

  @override
  final User? currentUser;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseUser implements User {
  _FakeFirebaseUser(this.uid);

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
  final updatedAt = DateTime.utc(2026, 1, 3, 4, 5);

  Map<String, dynamic> requestData({
    Map<String, dynamic> overrides = const {},
  }) => {
    'senderUid': 'student-a',
    'receiverUid': 'student-b',
    'offeredSkill': 'Dart',
    'requestedSkill': 'Design',
    'status': 'pending',
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
    ...overrides,
  };

  test('round trips the private request schema and document ID', () {
    final request = SwapRequest.fromFirestore(
      'request-id',
      requestData(overrides: {'message': 'Interested in exchanging skills?'}),
    );

    expect(request.id, 'request-id');
    expect(request.senderUid, 'student-a');
    expect(request.receiverUid, 'student-b');
    expect(request.offeredSkill, 'Dart');
    expect(request.requestedSkill, 'Design');
    expect(request.status, SwapRequestStatus.pending);
    expect(request.createdAt, createdAt);
    expect(request.updatedAt, updatedAt);
    expect(request.message, 'Interested in exchanging skills?');

    expect(request.toFirestore(), {
      'senderUid': 'student-a',
      'receiverUid': 'student-b',
      'offeredSkill': 'Dart',
      'requestedSkill': 'Design',
      'status': 'pending',
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      'message': 'Interested in exchanging skills?',
    });
  });

  test('message is omitted when it is not supplied', () {
    final request = SwapRequest.fromFirestore('request-id', requestData());

    expect(request.message, isNull);
    expect(request.toFirestore(), isNot(contains('message')));
  });

  test('rejects invalid statuses, self-requests, and malformed timestamps', () {
    expect(
      () => SwapRequest.fromFirestore(
        'request-id',
        requestData(overrides: {'status': 'cancelled'}),
      ),
      throwsFormatException,
    );
    expect(
      () => SwapRequest.fromFirestore(
        'request-id',
        requestData(overrides: {'receiverUid': 'student-a'}),
      ),
      throwsFormatException,
    );
    expect(
      () => SwapRequest.fromFirestore(
        'request-id',
        requestData(overrides: {'createdAt': 'not-a-timestamp'}),
      ),
      throwsFormatException,
    );
  });

  test('rejects malformed or oversized optional messages', () {
    expect(
      () => SwapRequest.fromFirestore(
        'request-id',
        requestData(overrides: {'message': 42}),
      ),
      throwsFormatException,
    );
    expect(
      () => SwapRequest.fromFirestore(
        'request-id',
        requestData(overrides: {'message': 'x' * 501}),
      ),
      throwsFormatException,
    );
  });

  test('request service requires Firebase Authentication', () {
    final service = CloudFirestoreService(
      auth: _FakeFirebaseAuth(null),
      firestore: _UnusedFirestore(),
    );

    expect(() => service.watchIncomingRequests(), throwsStateError);
    expect(() => service.watchOutgoingRequests(), throwsStateError);
  });

  test(
    'request service rejects a receiver matching the authenticated UID',
    () async {
      final service = CloudFirestoreService(
        auth: _FakeFirebaseAuth(_FakeFirebaseUser('student-a')),
        firestore: _UnusedFirestore(),
      );

      await expectLater(
        service.createSwapRequest(
          receiverUid: 'student-a',
          offeredSkill: 'Dart',
          requestedSkill: 'Design',
        ),
        throwsArgumentError,
      );
    },
  );
}
