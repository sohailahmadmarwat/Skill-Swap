import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/conversation.dart';
import 'package:skill_swap/models/message.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/screens/messages_screen.dart';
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

class _FakeMessagesService extends CloudFirestoreService {
  _FakeMessagesService()
    : super(auth: _FakeFirebaseAuth(), firestore: _UnusedFirestore());

  final StreamController<List<Conversation>> conversations =
      StreamController<List<Conversation>>.broadcast(sync: true);
  final Map<String, StreamController<List<ConversationMessage>>> messages = {};
  final Map<String, Student> profiles = {};
  int conversationWatchCalls = 0;
  final List<String> messageWatchIds = [];
  final List<String> profileLookups = [];
  Object? profileError;

  @override
  String? get currentUserUid => 'current-uid';

  @override
  Stream<List<Conversation>> watchConversations() {
    conversationWatchCalls++;
    return conversations.stream;
  }

  @override
  Stream<List<ConversationMessage>> watchMessages(String requestId) {
    messageWatchIds.add(requestId);
    return messages
        .putIfAbsent(
          requestId,
          () =>
              StreamController<List<ConversationMessage>>.broadcast(sync: true),
        )
        .stream;
  }

  @override
  Future<Student?> getPublicProfile(String uid) async {
    profileLookups.add(uid);
    final error = profileError;
    profileError = null;
    if (error != null) throw error;
    return profiles[uid];
  }

  Future<void> close() async {
    await conversations.close();
    for (final controller in messages.values) {
      await controller.close();
    }
  }
}

const publicStudent = Student(
  id: 'other-uid',
  name: 'Public Student',
  department: 'Engineering',
  teaches: 'Dart',
  wants: 'Design',
  rating: 0,
  image: null,
);

Conversation conversation({
  String id = 'accepted-request',
  List<String> participants = const ['current-uid', 'other-uid'],
}) {
  final now = DateTime.utc(2026, 1, 2, 9);
  return Conversation(
    id: id,
    requestId: id,
    participantUids: participants,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  final services = <_FakeMessagesService>[];

  _FakeMessagesService createService() {
    final service = _FakeMessagesService()
      ..profiles['other-uid'] = publicStudent;
    services.add(service);
    return service;
  }

  Future<void> pumpUi(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  Future<void> openScreen(
    WidgetTester tester,
    _FakeMessagesService service,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MessagesScreen(firestoreService: service),
        routes: {
          '/chat': (context) => Scaffold(
            body: Text(
              'Chat request ${ModalRoute.of(context)?.settings.arguments}',
            ),
          ),
        },
      ),
    );
    await tester.pump();
  }

  setUp(() {
    services.clear();
  });

  tearDown(() async {
    for (final service in services) {
      await service.close();
    }
  });

  testWidgets('shows loading and empty conversation states', (tester) async {
    final service = createService();
    await openScreen(tester, service);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(service.conversationWatchCalls, 1);

    service.conversations.add(const []);
    await pumpUi(tester);
    expect(
      find.text(
        'No conversations yet. Accepted swap requests will appear here.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('conversation stream errors can be retried', (tester) async {
    final service = createService();
    await openScreen(tester, service);
    service.conversations.addError(StateError('offline'));
    await pumpUi(tester);

    expect(find.textContaining('Could not load conversations'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(service.conversationWatchCalls, 2);

    service.conversations.add(const []);
    await pumpUi(tester);
    expect(find.textContaining('No conversations yet'), findsOneWidget);
  });

  testWidgets('shows public participant and latest message then opens chat', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    service.conversations.add([conversation()]);
    await pumpUi(tester);

    expect(service.profileLookups, ['other-uid']);
    expect(service.messageWatchIds, ['accepted-request']);
    expect(find.text('Public Student'), findsOneWidget);

    service.messages['accepted-request']!.add([
      ConversationMessage(
        id: 'message-1',
        senderUid: 'other-uid',
        text: 'Ready to start?',
        createdAt: DateTime.utc(2026, 1, 2, 9, 5),
      ),
    ]);
    await pumpUi(tester);
    expect(find.text('Ready to start?'), findsOneWidget);

    await tester.tap(find.text('Public Student'));
    await pumpUi(tester);
    expect(find.text('Chat request accepted-request'), findsOneWidget);
  });

  testWidgets('missing public profiles and message errors degrade gracefully', (
    tester,
  ) async {
    final service = createService()..profileError = StateError('offline');
    await openScreen(tester, service);
    service.conversations.add([conversation()]);
    await pumpUi(tester);

    expect(find.text('Student unavailable'), findsOneWidget);
    service.messages['accepted-request']!.addError(StateError('offline'));
    await pumpUi(tester);
    expect(find.text('Message preview unavailable'), findsOneWidget);
  });
}
