import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/conversation.dart';
import 'package:skill_swap/models/message.dart';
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

  Map<String, dynamic> conversationData({
    Map<String, dynamic> overrides = const {},
  }) => {
    'requestId': 'request-id',
    'participantUids': ['student-a', 'student-b'],
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
    ...overrides,
  };

  Map<String, dynamic> messageData({
    Map<String, dynamic> overrides = const {},
  }) => {
    'senderUid': 'student-a',
    'text': 'Hello, SkillSwap.',
    'createdAt': Timestamp.fromDate(createdAt),
    ...overrides,
  };

  test('conversation model round-trips the approved schema', () {
    final conversation = Conversation.fromFirestore(
      'request-id',
      conversationData(),
    );

    expect(conversation.id, 'request-id');
    expect(conversation.requestId, 'request-id');
    expect(conversation.participantUids, ['student-a', 'student-b']);
    expect(conversation.createdAt, createdAt);
    expect(conversation.updatedAt, updatedAt);
    expect(conversation.toFirestore(), {
      'requestId': 'request-id',
      'participantUids': ['student-a', 'student-b'],
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    });
  });

  test('conversation model rejects malformed identity and timestamps', () {
    expect(
      () => Conversation.fromFirestore('different-id', conversationData()),
      throwsFormatException,
    );
    expect(
      () => Conversation.fromFirestore(
        'request-id',
        conversationData(
          overrides: {
            'participantUids': ['student-a', 'student-a'],
          },
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => Conversation.fromFirestore(
        'request-id',
        conversationData(overrides: {'createdAt': 'not-a-timestamp'}),
      ),
      throwsFormatException,
    );
  });

  test('message model round-trips sender, text, and timestamp', () {
    final message = ConversationMessage.fromFirestore(
      'message-id',
      messageData(),
    );

    expect(message.id, 'message-id');
    expect(message.senderUid, 'student-a');
    expect(message.text, 'Hello, SkillSwap.');
    expect(message.createdAt, createdAt);
    expect(message.toFirestore(), {
      'senderUid': 'student-a',
      'text': 'Hello, SkillSwap.',
      'createdAt': Timestamp.fromDate(createdAt),
    });
  });

  test(
    'message model rejects empty, untrimmed, oversized, and malformed data',
    () {
      for (final text in [
        '',
        '   ',
        ' leading',
        'trailing ',
        'x' * (ConversationMessage.maxTextLength + 1),
      ]) {
        expect(
          () => ConversationMessage.fromFirestore(
            'message-id',
            messageData(overrides: {'text': text}),
          ),
          throwsFormatException,
        );
      }

      expect(
        () => ConversationMessage.fromFirestore(
          'message-id',
          messageData(overrides: {'createdAt': 'not-a-timestamp'}),
        ),
        throwsFormatException,
      );
    },
  );

  test('chat streams and writes require an authenticated user', () async {
    final service = CloudFirestoreService(
      auth: _FakeFirebaseAuth(null),
      firestore: _UnusedFirestore(),
    );

    expect(() => service.watchConversations(), throwsStateError);
    expect(() => service.watchMessages('request-id'), throwsStateError);
    expect(
      () => service.generateMessageId(requestId: 'request-id'),
      throwsStateError,
    );
    await expectLater(
      service.ensureConversationForAcceptedRequest('request-id'),
      throwsStateError,
    );
    await expectLater(
      service.sendMessage(
        requestId: 'request-id',
        messageId: 'message-id',
        text: 'Hello',
      ),
      throwsStateError,
    );
  });

  test(
    'chat service rejects invalid IDs and message bodies before Firestore',
    () async {
      final service = CloudFirestoreService(
        auth: _FakeFirebaseAuth(_FakeFirebaseUser('student-a')),
        firestore: _UnusedFirestore(),
      );

      expect(() => service.watchMessages('/invalid'), throwsArgumentError);
      expect(
        () => service.generateMessageId(requestId: ''),
        throwsArgumentError,
      );
      await expectLater(
        service.ensureConversationForAcceptedRequest(''),
        throwsArgumentError,
      );
      await expectLater(
        service.sendMessage(
          requestId: 'request-id',
          messageId: 'message-id',
          text: '   ',
        ),
        throwsArgumentError,
      );
      await expectLater(
        service.sendMessage(
          requestId: 'request-id',
          messageId: 'message-id',
          text: 'x' * (ConversationMessage.maxTextLength + 1),
        ),
        throwsArgumentError,
      );
      await expectLater(
        service.sendMessage(
          requestId: 'request-id',
          messageId: '/invalid',
          text: 'Hello',
        ),
        throwsArgumentError,
      );
    },
  );
}
