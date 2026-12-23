import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/account_state.dart';
import 'package:skill_swap/models/conversation.dart';
import 'package:skill_swap/models/message.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/screens/chat_screen.dart';
import 'package:skill_swap/services/app_activity.dart';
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
  final List<MessageReply?> sentReplies = [];
  final StreamController<Conversation?> conversation =
      StreamController<Conversation?>.broadcast(sync: true);
  List<ConversationMessage> older = const [];
  int markedRead = 0;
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
  Stream<Conversation?> watchConversation(String requestId) =>
      conversation.stream;

  @override
  Stream<({bool online, DateTime lastSeen})?> watchPresence(String uid) =>
      Stream.value((online: true, lastSeen: DateTime.utc(2026, 1, 2)));

  @override
  Future<void> markConversationRead(String requestId) async => markedRead++;

  @override
  Future<List<ConversationMessage>> getOlderMessages(
    String requestId,
    DateTime before,
  ) async => older;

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
    MessageReply? replyTo,
  }) async {
    sentReplies.add(replyTo);
    sentTexts.add(text);
    sentMessageIds.add(messageId);
    final completion = sendCompleter;
    if (completion != null) await completion.future;
    final error = nextSendError;
    nextSendError = null;
    if (error != null) throw error;
    return 'sent-message-id';
  }

  Future<void> close() async {
    await messages.close();
    await conversation.close();
  }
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
    ChatScreen.unsent.clear();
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

    expect(find.textContaining('First'), findsOneWidget);
    expect(find.textContaining('Second'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chat-message-received-from-other')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('chat-message-sent-from-me')),
      findsOneWidget,
    );
  });

  Finder input() => find.byKey(const ValueKey('chatMessageInput'));
  Finder sendButton() => find.byKey(const ValueKey('chatSendButton'));
  String draft(WidgetTester tester) =>
      tester.widget<TextField>(input()).controller!.text;

  Future<_FakeChatService> openEmptyChat(WidgetTester tester) async {
    final service = createService();
    await openChat(tester, service);
    await pumpUi(tester);
    service.messages.add(const []);
    await pumpUi(tester);
    return service;
  }

  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(input(), text);
    await tester.pump();
    await tester.tap(sendButton());
    await tester.pump();
  }

  testWidgets('a message shows at once, before a slow connection sends it', (
    tester,
  ) async {
    final service = await openEmptyChat(tester);
    // With nothing to send, the same spot offers a voice message instead.
    expect(sendButton(), findsNothing);
    expect(find.byKey(const ValueKey('chatVoiceButton')), findsOneWidget);
    await tester.enterText(input(), '   ');
    await tester.pump();
    expect(sendButton(), findsNothing);

    service.sendCompleter = Completer<void>();
    await send(tester, '  Hello  ');
    expect(service.sentTexts, ['Hello']);
    expect(draft(tester), isEmpty);
    expect(find.textContaining('Hello'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Sending')), findsOneWidget);

    service.sendCompleter!.complete();
    await pumpUi(tester);
    expect(find.textContaining('Hello'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Sending')), findsNothing);

    // The copy from the server replaces it instead of adding a second one.
    service.messages.add([
      message(id: 'client-message-1', senderUid: 'current-uid', text: 'Hello'),
    ]);
    await pumpUi(tester);
    expect(find.textContaining('Hello'), findsOneWidget);
  });

  testWidgets('messages written quickly are sent in order', (tester) async {
    final service = await openEmptyChat(tester);
    service.sendCompleter = Completer<void>();
    await send(tester, 'One');
    await send(tester, 'Two');
    expect(service.sentTexts, ['One']);
    expect(
      tester.getTopLeft(find.textContaining('One')).dy,
      lessThan(tester.getTopLeft(find.textContaining('Two')).dy),
    );

    service.sendCompleter!.complete();
    await pumpUi(tester);
    expect(service.sentTexts, ['One', 'Two']);
    expect(service.sentMessageIds, ['client-message-1', 'client-message-2']);
  });

  testWidgets('a failed message stays visible and can be retried', (
    tester,
  ) async {
    final service = await openEmptyChat(tester)
      ..nextSendError = StateError('offline');
    const text = 'Please help me practice.';
    await send(tester, text);
    await pumpUi(tester);

    expect(find.textContaining('Message was not sent'), findsOneWidget);
    expect(find.textContaining(text), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chatRetrySendButton')));
    await pumpUi(tester);
    // The same ID, so it cannot arrive twice.
    expect(service.sentMessageIds, ['client-message-1', 'client-message-1']);
    expect(find.textContaining('Message was not sent'), findsNothing);
  });

  testWidgets('an unsent message survives leaving the chat', (tester) async {
    final first = await openEmptyChat(tester)
      ..nextSendError = StateError('offline');
    await send(tester, 'Still here');
    await pumpUi(tester);
    expect(first.sentTexts, ['Still here']);
    await tester.pumpWidget(const SizedBox());

    final second = await openEmptyChat(tester);
    expect(second.sentTexts, ['Still here']);
    expect(find.textContaining('Still here'), findsOneWidget);
  });

  testWidgets('a long press offers a reply, which is sent with the quote', (
    tester,
  ) async {
    final service = createService();
    await openChat(tester, service);
    await pumpUi(tester);
    service.messages.add([
      message(id: 'question', senderUid: 'other-uid', text: 'Free on Friday?'),
    ]);
    await pumpUi(tester);

    await tester.longPress(find.textContaining('Free on Friday?'));
    await pumpUi(tester);
    await tester.tap(find.text('Reply'));
    await pumpUi(tester);
    await send(tester, 'Yes');
    await pumpUi(tester);
    expect(service.sentReplies.single?.id, 'question');
    expect(service.sentReplies.single?.text, 'Free on Friday?');
  });

  testWidgets('unread messages are marked read, and ticks follow the reader', (
    tester,
  ) async {
    final service = createService();
    await openChat(tester, service);
    await pumpUi(tester);
    service.messages.add([
      message(id: 'mine', senderUid: 'current-uid', text: 'Done'),
    ]);
    await pumpUi(tester);
    expect(find.bySemanticsLabel(RegExp('Sent')), findsOneWidget);
    expect(service.markedRead, 0);

    final now = DateTime.utc(2026, 1, 2, 10);
    service.conversation.add(
      Conversation(
        id: 'accepted-request',
        requestId: 'accepted-request',
        participantUids: const ['other-uid', 'current-uid'],
        createdAt: now,
        updatedAt: now,
        unread: const {'current-uid': 2},
        readAt: {'other-uid': now},
      ),
    );
    await pumpUi(tester);
    expect(service.markedRead, 1);
    expect(find.bySemanticsLabel(RegExp('Read')), findsOneWidget);
  });

  testWidgets('messages from before the chat was deleted stay hidden', (
    tester,
  ) async {
    final activity = AppActivity.instance;
    activity.updateAccountState(
      AccountState(
        clearedChats: {'accepted-request': DateTime.utc(2026, 1, 2, 9, 10)},
      ),
    );
    addTearDown(() => activity.reset(null));
    final service = createService();
    await openChat(tester, service);
    await pumpUi(tester);
    service.messages.add([
      message(id: 'old', senderUid: 'other-uid', text: 'Before', minute: 5),
      message(id: 'new', senderUid: 'other-uid', text: 'After', minute: 15),
    ]);
    await pumpUi(tester);
    expect(find.textContaining('Before'), findsNothing);
    expect(find.textContaining('After'), findsOneWidget);
  });
}
