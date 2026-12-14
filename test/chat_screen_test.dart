import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/conversation.dart';
import 'package:skill_swap/models/message.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/screens/chat_screen.dart';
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

class _FakeChatService extends CloudFirestoreService {
  _FakeChatService()
    : super(auth: _FakeFirebaseAuth(), firestore: _UnusedFirestore());

  final StreamController<List<ConversationMessage>> messages =
      StreamController<List<ConversationMessage>>.broadcast(sync: true);
  final List<String> ensuredRequestIds = [];
  final List<String> watchedRequestIds = [];
  final List<String> sentTexts = [];
  final List<String> sentMessageIds = [];
  final Set<String> acceptedRequestIds = {'accepted-request'};
  int _nextMessageId = 0;
  Student? profile = const Student(
    id: 'other-uid',
    name: 'Chat Partner',
    department: 'Engineering',
    teaches: 'Design',
    wants: 'Dart',
    rating: 0,
  );
  Completer<Conversation>? ensureCompleter;
  Completer<void>? sendCompleter;
  Object? nextSendError;

  @override
  String? get currentUserUid => 'current-uid';

  Conversation _conversation(String requestId) {
    final now = DateTime.utc(2026, 1, 2, 9);
    return Conversation(
      id: requestId,
      requestId: requestId,
      participantUids: const ['other-uid', 'current-uid'],
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  Future<Conversation> ensureConversationForAcceptedRequest(
    String requestId,
  ) async {
    ensuredRequestIds.add(requestId);
    final completion = ensureCompleter;
    if (completion != null) return completion.future;
    if (!acceptedRequestIds.contains(requestId)) {
      throw StateError('Only accepted swap requests can start a chat.');
    }
    return _conversation(requestId);
  }

  @override
  Stream<List<ConversationMessage>> watchMessages(String requestId) {
    watchedRequestIds.add(requestId);
    return messages.stream;
  }

  @override
  Future<Student?> getPublicProfile(String uid) async => profile;

  @override
  String generateMessageId({required String requestId}) {
    _nextMessageId++;
    return 'client-message-$_nextMessageId';
  }

  @override
  Future<String> sendMessage({
    required String requestId,
    required String messageId,
    required String text,
  }) async {
    sentTexts.add(text);
    sentMessageIds.add(messageId);
    final completion = sendCompleter;
    if (completion != null) await completion.future;
    final error = nextSendError;
    nextSendError = null;
    if (error != null) throw error;
    return 'sent-message-id';
  }

  Future<void> close() => messages.close();
}

ConversationMessage message({
  required String id,
  required String senderUid,
  required String text,
  int minute = 5,
}) => ConversationMessage(
  id: id,
  senderUid: senderUid,
  text: text,
  createdAt: DateTime.utc(2026, 1, 2, 9, minute),
);

void main() {
  final services = <_FakeChatService>[];

  _FakeChatService createService() {
    final service = _FakeChatService();
    services.add(service);
    return service;
  }

  Future<void> pumpUi(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  Future<void> openChat(
    WidgetTester tester,
    _FakeChatService service, {
    String requestId = 'accepted-request',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(requestId: requestId, firestoreService: service),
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

  testWidgets('loads accepted conversation and shows empty message state', (
    tester,
  ) async {
    final service = createService()
      ..ensureCompleter = Completer<Conversation>();
    await openChat(tester, service);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    final now = DateTime.utc(2026, 1, 2, 9);
    service.ensureCompleter!.complete(
      Conversation(
        id: 'accepted-request',
        requestId: 'accepted-request',
        participantUids: const ['other-uid', 'current-uid'],
        createdAt: now,
        updatedAt: now,
      ),
    );
    await pumpUi(tester);
    expect(service.watchedRequestIds, ['accepted-request']);

    service.messages.add(const []);
    await pumpUi(tester);
    expect(
      find.text('No messages yet. Send a message to start the conversation.'),
      findsOneWidget,
    );
    expect(find.text('Chat Partner'), findsOneWidget);
  });

  testWidgets('blocks pending and rejected request IDs before message access', (
    tester,
  ) async {
    final service = createService();
    for (final requestId in ['pending-request', 'rejected-request']) {
      await openChat(tester, service, requestId: requestId);
      await pumpUi(tester);
      expect(
        find.text(
          'Chat is available only to participants in an accepted swap request.',
        ),
        findsOneWidget,
      );
      expect(service.watchedRequestIds, isEmpty);
    }
  });

  testWidgets('schedule shortcut passes the accepted request ID', (
    tester,
  ) async {
    final service = createService();
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          requestId: 'accepted-request',
          firestoreService: service,
        ),
        routes: {
          '/schedule': (context) => Scaffold(
            body: Text(
              'Schedule request ${ModalRoute.of(context)?.settings.arguments}',
            ),
          ),
        },
      ),
    );
    await pumpUi(tester);

    await tester.tap(find.byTooltip('Schedule session'));
    await pumpUi(tester);

    expect(find.text('Schedule request accepted-request'), findsOneWidget);
  });

  testWidgets('message stream errors can be retried', (tester) async {
    final service = createService();
    await openChat(tester, service);
    await pumpUi(tester);

    service.messages.addError(StateError('offline'));
    await pumpUi(tester);
    expect(find.text('Could not load messages. Please retry.'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await pumpUi(tester);
    expect(service.watchedRequestIds, ['accepted-request', 'accepted-request']);

    service.messages.add(const []);
    await pumpUi(tester);
    expect(
      find.text('No messages yet. Send a message to start the conversation.'),
      findsOneWidget,
    );
  });

  testWidgets('shows chronological messages and styles each sender', (
    tester,
  ) async {
    final service = createService();
    await openChat(tester, service);
    await pumpUi(tester);
    service.messages.add([
      message(id: 'from-other', senderUid: 'other-uid', text: 'First'),
      message(id: 'from-me', senderUid: 'current-uid', text: 'Second'),
    ]);
    await pumpUi(tester);

    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chat-message-received-from-other')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('chat-message-sent-from-me')),
      findsOneWidget,
    );
  });

  testWidgets(
    'rejects whitespace and clears input only after successful send',
    (tester) async {
      final service = createService();
      await openChat(tester, service);
      await pumpUi(tester);
      service.messages.add(const []);
      await pumpUi(tester);

      final sendButton = find.byKey(const ValueKey('chatSendButton'));
      // With nothing to send, the same spot offers a voice message instead.
      expect(sendButton, findsNothing);
      expect(find.byKey(const ValueKey('chatVoiceButton')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('chatMessageInput')),
        '   ',
      );
      await tester.pump();
      expect(sendButton, findsNothing);
      expect(service.sentTexts, isEmpty);

      service.sendCompleter = Completer<void>();
      await tester.enterText(
        find.byKey(const ValueKey('chatMessageInput')),
        '  Hello  ',
      );
      await tester.pump();
      await tester.tap(sendButton);
      await tester.pump();
      expect(service.sentTexts, ['Hello']);
      expect(tester.widget<IconButton>(sendButton).onPressed, isNull);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('chatMessageInput')))
            .enabled,
        isFalse,
      );

      service.sendCompleter!.complete();
      await pumpUi(tester);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('chatMessageInput')))
            .controller!
            .text,
        isEmpty,
      );
    },
  );

  testWidgets('failed send preserves text and permits retry', (tester) async {
    final service = createService()..nextSendError = StateError('offline');
    await openChat(tester, service);
    await pumpUi(tester);
    service.messages.add(const []);
    await pumpUi(tester);

    const text = 'Please help me practice.';
    await tester.enterText(
      find.byKey(const ValueKey('chatMessageInput')),
      text,
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chatSendButton')));
    await pumpUi(tester);

    expect(find.textContaining('Message was not sent'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('chatMessageInput')))
          .controller!
          .text,
      text,
    );
    final retryButton = find.byKey(const ValueKey('chatRetrySendButton'));
    expect(retryButton, findsOneWidget);
    await tester.tap(retryButton);
    await pumpUi(tester);
    expect(service.sentTexts, [text, text]);
    expect(service.sentMessageIds, ['client-message-1', 'client-message-1']);
    expect(service._nextMessageId, 1);
  });

  testWidgets('a changed failed draft starts a new send operation', (
    tester,
  ) async {
    final service = createService()..nextSendError = StateError('offline');
    await openChat(tester, service);
    await pumpUi(tester);
    service.messages.add(const []);
    await pumpUi(tester);

    final input = find.byKey(const ValueKey('chatMessageInput'));
    await tester.enterText(input, 'First attempt');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chatSendButton')));
    await pumpUi(tester);
    await tester.enterText(input, 'Edited message');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chatSendButton')));
    await pumpUi(tester);

    expect(service.sentTexts, ['First attempt', 'Edited message']);
    expect(service.sentMessageIds, ['client-message-1', 'client-message-2']);
  });

  testWidgets('rapid repeat taps submit only one in-flight operation', (
    tester,
  ) async {
    final service = createService()..sendCompleter = Completer<void>();
    await openChat(tester, service);
    await pumpUi(tester);
    service.messages.add(const []);
    await pumpUi(tester);

    await tester.enterText(
      find.byKey(const ValueKey('chatMessageInput')),
      'One message',
    );
    await tester.pump();
    final sendButton = find.byKey(const ValueKey('chatSendButton'));
    await tester.tap(sendButton);
    await tester.pump();
    await tester.tap(sendButton);
    await tester.pump();

    expect(service.sentTexts, ['One message']);
    expect(service.sentMessageIds, ['client-message-1']);
    service.sendCompleter!.complete();
    await pumpUi(tester);
  });
}
