import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/conversation.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/swap_request.dart';
import 'package:skill_swap/screens/schedule_screen.dart';
import 'package:skill_swap/screens/swap_requests_screen.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';
import 'package:skill_swap/widgets/app_drawer.dart';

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

  final StreamController<List<SwapRequest>> incoming =
      StreamController<List<SwapRequest>>.broadcast(sync: true);
  final StreamController<List<SwapRequest>> outgoing =
      StreamController<List<SwapRequest>>.broadcast(sync: true);
  final Map<String, Student> profiles = {};
  final Set<String> profileFailures = {};
  final List<String> profileLookups = [];
  final List<String> acceptedRequestIds = [];
  final List<String> rejectedRequestIds = [];
  final List<String> ensuredConversationIds = [];
  final List<String> verifiedSchedulingRequestIds = [];
  int incomingCalls = 0;
  int outgoingCalls = 0;
  Completer<void>? actionCompleter;
  Object? nextAcceptError;
  Object? nextRejectError;
  Object? nextEnsureError;
  Object? nextScheduleVerificationError;

  @override
  String? get currentUserUid => 'current-uid';

  @override
  Stream<List<SwapRequest>> watchIncomingRequests() {
    incomingCalls++;
    return incoming.stream;
  }

  @override
  Stream<List<SwapRequest>> watchOutgoingRequests() {
    outgoingCalls++;
    return outgoing.stream;
  }

  @override
  Future<Student?> getPublicProfile(String uid) async {
    profileLookups.add(uid);
    if (profileFailures.remove(uid)) {
      throw StateError('Profile service unavailable');
    }
    return profiles[uid];
  }

  @override
  Future<void> acceptSwapRequest(String requestId) async {
    acceptedRequestIds.add(requestId);
    final completion = actionCompleter;
    if (completion != null) await completion.future;
    final error = nextAcceptError;
    nextAcceptError = null;
    if (error != null) throw error;
  }

  final List<String> withdrawnRequestIds = [];

  @override
  Future<void> withdrawSwapRequest(String requestId) async =>
      withdrawnRequestIds.add(requestId);

  @override
  Future<void> rejectSwapRequest(String requestId) async {
    rejectedRequestIds.add(requestId);
    final completion = actionCompleter;
    if (completion != null) await completion.future;
    final error = nextRejectError;
    nextRejectError = null;
    if (error != null) throw error;
  }

  @override
  Future<Conversation> ensureConversationForAcceptedRequest(
    String requestId,
  ) async {
    ensuredConversationIds.add(requestId);
    final error = nextEnsureError;
    nextEnsureError = null;
    if (error != null) throw error;
    final now = DateTime.utc(2026, 1, 2);
    return Conversation(
      id: requestId,
      requestId: requestId,
      participantUids: const ['sender-uid', 'receiver-uid'],
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  Future<SwapRequest> getAcceptedSwapRequestForScheduling(
    String requestId,
  ) async {
    verifiedSchedulingRequestIds.add(requestId);
    final error = nextScheduleVerificationError;
    nextScheduleVerificationError = null;
    if (error != null) throw error;
    return request(
      id: requestId,
      senderUid: 'current-uid',
      receiverUid: 'receiver-uid',
      status: SwapRequestStatus.accepted,
    );
  }

  Future<void> close() async {
    await incoming.close();
    await outgoing.close();
  }
}

const senderProfile = Student(
  id: 'sender-uid',
  name: 'Request Sender',
  department: 'Computer Science',
  teaches: 'Dart',
  wants: 'Design',
  rating: 0,
  teachSkills: ['Dart'],
  learnSkills: ['Design'],
);

const receiverProfile = Student(
  id: 'receiver-uid',
  name: 'Request Receiver',
  department: 'Software Engineering',
  teaches: 'Design',
  wants: 'Dart',
  rating: 0,
  teachSkills: ['Design'],
  learnSkills: ['Dart'],
);

SwapRequest request({
  String id = 'request-1',
  String senderUid = 'sender-uid',
  String receiverUid = 'receiver-uid',
  SwapRequestStatus status = SwapRequestStatus.pending,
  String? message = 'Let us exchange these skills.',
}) {
  final createdAt = DateTime(2026, 1, 2, 3, 4);
  return SwapRequest(
    id: id,
    senderUid: senderUid,
    receiverUid: receiverUid,
    offeredSkill: 'Dart',
    requestedSkill: 'Design',
    status: status,
    createdAt: createdAt,
    updatedAt: createdAt,
    message: message,
  );
}

void main() {
  final services = <_FakeRequestService>[];

  setUp(() {
    services.clear();
  });

  tearDown(() async {
    for (final service in services) {
      await service.close();
    }
  });

  _FakeRequestService createService() {
    final service = _FakeRequestService()
      ..profiles['sender-uid'] = senderProfile
      ..profiles['receiver-uid'] = receiverProfile;
    services.add(service);
    return service;
  }

  Future<void> openScreen(
    WidgetTester tester,
    _FakeRequestService service,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SwapRequestsScreen(firestoreService: service),
        routes: {
          '/schedule': (context) => Scaffold(
            body: Text(
              'Schedule route ${ModalRoute.of(context)?.settings.arguments}',
            ),
          ),
          '/chat': (context) => Scaffold(
            appBar: AppBar(
              leading: IconButton(
                key: const ValueKey('backToRequests'),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back),
              ),
            ),
            body: Text(
              'Chat route ${ModalRoute.of(context)?.settings.arguments}',
            ),
          ),
        },
      ),
    );
    await tester.pump();
  }

  Future<void> pumpUi(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> dismissSnackBar(WidgetTester tester) async {
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .hideCurrentSnackBar();
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('switches tabs and uses the matching request streams', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    expect(service.incomingCalls, greaterThan(0));

    service.incoming.add([request()]);
    await pumpUi(tester);
    expect(find.text('Request Sender'), findsOneWidget);

    await tester.tap(find.text('Outgoing'));
    await pumpUi(tester);
    expect(service.outgoingCalls, greaterThan(0));

    service.outgoing.add([
      request(
        id: 'outgoing-request',
        senderUid: 'current-uid',
        receiverUid: 'receiver-uid',
        message: null,
      ),
    ]);
    await pumpUi(tester);
    expect(find.text('Request Receiver'), findsOneWidget);
    expect(service.profileLookups, contains('receiver-uid'));
    expect(find.text('Accept'), findsNothing);
    expect(find.text('Decline'), findsNothing);
  });

  testWidgets('shows loading and separate empty states for both tabs', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    service.incoming.add(const []);
    await pumpUi(tester);
    expect(find.text('You have no incoming requests yet.'), findsOneWidget);

    await tester.tap(find.text('Outgoing'));
    await pumpUi(tester);
    service.outgoing.add(const []);
    await pumpUi(tester);
    expect(find.text('You have not sent any requests yet.'), findsOneWidget);
  });

  testWidgets('shows incoming sender profile, request details, and statuses', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    service.incoming.add([
      request(),
      request(id: 'accepted-request', status: SwapRequestStatus.accepted),
      request(id: 'rejected-request', status: SwapRequestStatus.rejected),
    ]);
    await pumpUi(tester);

    expect(find.text('Request Sender'), findsWidgets);
    expect(find.text('Computer Science'), findsWidgets);
    expect(find.text('They teach:'), findsWidgets);
    expect(find.text('Dart'), findsWidgets);
    expect(find.text('You teach:'), findsWidgets);
    expect(find.text('Design'), findsWidgets);
    expect(find.text('Let us exchange these skills.'), findsWidgets);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Accepted'), findsOneWidget);
    expect(find.text('Sent 02/01/2026'), findsWidgets);
    expect(service.profileLookups, contains('sender-uid'));

    service.incoming.add([
      request(id: 'rejected-request', status: SwapRequestStatus.rejected),
    ]);
    await pumpUi(tester);
    expect(find.text('Declined'), findsOneWidget);
  });

  testWidgets('shows profile loading errors with a retry action', (
    tester,
  ) async {
    final service = createService()..profileFailures.add('sender-uid');
    await openScreen(tester, service);
    service.incoming.add([request()]);
    await pumpUi(tester);

    expect(find.text('Could not load this student profile.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await pumpUi(tester);
    expect(find.text('Request Sender'), findsOneWidget);
    expect(service.profileLookups, ['sender-uid', 'sender-uid']);
  });

  testWidgets('request stream errors can be retried', (tester) async {
    final service = createService();
    await openScreen(tester, service);
    service.incoming.addError(StateError('Stream unavailable'));
    await pumpUi(tester);

    expect(find.textContaining('Could not load requests'), findsOneWidget);
    final callsBeforeRetry = service.incomingCalls;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(service.incomingCalls, greaterThan(callsBeforeRetry));

    service.incoming.add([request()]);
    await pumpUi(tester);
    expect(find.text('Request Sender'), findsOneWidget);
  });

  testWidgets('accept and reject call the secure service and update feedback', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    service.incoming.add([request(), request(id: 'request-2')]);
    await pumpUi(tester);

    final acceptButton = find.byKey(const ValueKey('acceptRequest-request-1'));
    await tester.ensureVisible(acceptButton);
    await tester.tap(acceptButton);
    await pumpUi(tester);
    expect(service.acceptedRequestIds, ['request-1']);
    expect(service.ensuredConversationIds, ['request-1']);
    expect(find.text('Chat route request-1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('backToRequests')));
    await pumpUi(tester);
    expect(find.text('Swap request accepted.'), findsWidgets);

    await dismissSnackBar(tester);
    final rejectButton = find.byKey(const ValueKey('rejectRequest-request-2'));
    await tester.ensureVisible(rejectButton);
    await tester.tap(rejectButton);
    await pumpUi(tester);
    // Decline waits for the Undo window before it is sent.
    expect(service.rejectedRequestIds, isEmpty);
    expect(find.text('Request declined.'), findsOneWidget);
    expect(find.text('Undo'), findsWidgets);

    await tester.pump(SwapRequestsScreen.undoWindow);
    await pumpUi(tester);
    expect(service.rejectedRequestIds, ['request-2']);
    expect(find.text('Response saved'), findsWidgets);
  });

  testWidgets('declining can be undone before anything is sent', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    service.incoming.add([request()]);
    await pumpUi(tester);

    final rejectButton = find.byKey(const ValueKey('rejectRequest-request-1'));
    await tester.ensureVisible(rejectButton);
    await tester.tap(rejectButton);
    await pumpUi(tester);
    expect(find.text('Declining...'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('undoDecline-request-1')));
    await pumpUi(tester);
    await tester.pump(SwapRequestsScreen.undoWindow);
    await pumpUi(tester);

    expect(service.rejectedRequestIds, isEmpty);
    expect(
      find.byKey(const ValueKey('rejectRequest-request-1')),
      findsOneWidget,
    );
    expect(find.text('Pending'), findsOneWidget);
  });

  testWidgets('action progress prevents repeated taps', (tester) async {
    final service = createService()..actionCompleter = Completer<void>();
    await openScreen(tester, service);
    service.incoming.add([request()]);
    await pumpUi(tester);

    final acceptButton = find.byKey(const ValueKey('acceptRequest-request-1'));
    await tester.ensureVisible(acceptButton);
    await tester.tap(acceptButton);
    await tester.pump();
    expect(find.text('Updating...'), findsOneWidget);
    expect(service.acceptedRequestIds, ['request-1']);
    expect(service.ensuredConversationIds, isEmpty);

    service.actionCompleter!.complete();
    await pumpUi(tester);
    expect(service.ensuredConversationIds, ['request-1']);
    expect(find.text('Chat route request-1'), findsOneWidget);
  });

  testWidgets(
    'action errors are visible and the pending action can be retried',
    (tester) async {
      final service = createService()
        ..nextAcceptError = StateError('Permission denied');
      await openScreen(tester, service);
      service.incoming.add([request()]);
      await pumpUi(tester);

      final acceptButton = find.byKey(
        const ValueKey('acceptRequest-request-1'),
      );
      await tester.ensureVisible(acceptButton);
      await tester.tap(acceptButton);
      await pumpUi(tester);
      expect(find.textContaining('Permission denied'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('acceptRequest-request-1')),
        findsOneWidget,
      );

      await dismissSnackBar(tester);
      await tester.tap(acceptButton);
      await pumpUi(tester);
      expect(service.acceptedRequestIds, ['request-1', 'request-1']);
      expect(service.ensuredConversationIds, ['request-1']);
      expect(find.text('Swap request accepted.'), findsWidgets);
    },
  );

  testWidgets('only accepted requests offer chat and opening uses verifier', (
    tester,
  ) async {
    final service = createService();
    await openScreen(tester, service);
    service.incoming.add([
      request(id: 'pending-request'),
      request(id: 'accepted-request', status: SwapRequestStatus.accepted),
      request(id: 'rejected-request', status: SwapRequestStatus.rejected),
    ]);
    await pumpUi(tester);

    expect(
      find.byKey(const ValueKey('openChat-accepted-request')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('openChat-pending-request')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('openChat-rejected-request')),
      findsNothing,
    );

    final openChat = find.byKey(const ValueKey('openChat-accepted-request'));
    await tester.ensureVisible(openChat);
    await tester.pump();
    await tester.tap(openChat);
    await pumpUi(tester);
    expect(service.ensuredConversationIds, ['accepted-request']);
    expect(find.text('Chat route accepted-request'), findsOneWidget);
  });

  testWidgets(
    'only accepted requests offer scheduling and verify before open',
    (tester) async {
      final service = createService();
      await openScreen(tester, service);
      service.incoming.add([
        request(id: 'pending-request'),
        request(id: 'accepted-request', status: SwapRequestStatus.accepted),
        request(id: 'rejected-request', status: SwapRequestStatus.rejected),
      ]);
      await pumpUi(tester);

      expect(
        find.byKey(const ValueKey('scheduleRequest-accepted-request')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('scheduleRequest-pending-request')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('scheduleRequest-rejected-request')),
        findsNothing,
      );

      final schedule = find.byKey(
        const ValueKey('scheduleRequest-accepted-request'),
      );
      await tester.ensureVisible(schedule);
      await tester.pump();
      await tester.tap(schedule);
      await pumpUi(tester);
      expect(service.verifiedSchedulingRequestIds, ['accepted-request']);
      expect(find.text('Schedule route accepted-request'), findsOneWidget);
    },
  );

  testWidgets(
    'does not open scheduling when accepted request verification fails',
    (tester) async {
      final service = createService()
        ..nextScheduleVerificationError = StateError(
          'request is no longer accepted',
        );
      await openScreen(tester, service);
      service.incoming.add([
        request(id: 'accepted-request', status: SwapRequestStatus.accepted),
      ]);
      await pumpUi(tester);

      final schedule = find.byKey(
        const ValueKey('scheduleRequest-accepted-request'),
      );
      await tester.ensureVisible(schedule);
      await tester.tap(schedule);
      await pumpUi(tester);

      expect(service.verifiedSchedulingRequestIds, ['accepted-request']);
      expect(find.text('Schedule route accepted-request'), findsNothing);
      expect(
        find.textContaining('request is no longer accepted'),
        findsOneWidget,
      );
    },
  );

  testWidgets('does not navigate if accepted conversation setup fails', (
    tester,
  ) async {
    final service = createService()
      ..nextEnsureError = StateError('conversation unavailable');
    await openScreen(tester, service);
    service.incoming.add([
      request(id: 'accepted-request', status: SwapRequestStatus.accepted),
    ]);
    await pumpUi(tester);

    final openChat = find.byKey(const ValueKey('openChat-accepted-request'));
    await tester.ensureVisible(openChat);
    await tester.pump();
    await tester.tap(openChat);
    await pumpUi(tester);

    expect(service.ensuredConversationIds, ['accepted-request']);
    expect(
      find.textContaining('participants in an accepted request'),
      findsOneWidget,
    );
    expect(find.text('Chat route accepted-request'), findsNothing);
  });

  testWidgets('My Requests drawer item opens request management', (
    tester,
  ) async {
    final service = createService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(),
          drawer: const AppDrawer(currentRoute: '/none'),
          body: const Center(child: Text('Home')),
        ),
        routes: {
          '/swap-requests': (_) =>
              SwapRequestsScreen(firestoreService: service),
        },
      ),
    );

    await tester.tap(find.byIcon(Icons.menu));
    await pumpUi(tester);
    await tester.tap(find.text('My Requests'));
    await pumpUi(tester);

    expect(find.text('Incoming'), findsOneWidget);
    expect(find.text('Outgoing'), findsOneWidget);
  });

  testWidgets('Sessions drawer item opens the scheduling inbox', (
    tester,
  ) async {
    final service = createService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(),
          drawer: const AppDrawer(currentRoute: '/none'),
          body: const Center(child: Text('Home')),
        ),
        routes: {'/schedule': (_) => ScheduleScreen(firestoreService: service)},
      ),
    );

    await tester.tap(find.byIcon(Icons.menu));
    await pumpUi(tester);
    await tester.tap(find.text('Sessions'));
    await pumpUi(tester);

    expect(find.text('My Sessions'), findsOneWidget);
  });

  testWidgets('a sent request can be withdrawn after confirming', (
    tester,
  ) async {
    final service = _FakeRequestService();
    addTearDown(service.close);
    await tester.pumpWidget(
      MaterialApp(home: SwapRequestsScreen(firestoreService: service)),
    );
    await tester.tap(find.text('Outgoing'));
    await pumpUi(tester);
    service.outgoing.add([
      request(
        id: 'mine',
        senderUid: 'current-uid',
        receiverUid: 'receiver-uid',
        status: SwapRequestStatus.pending,
      ),
    ]);
    await pumpUi(tester);

    final withdraw = find.byKey(const ValueKey('withdrawRequest-mine'));
    await tester.ensureVisible(withdraw);
    await tester.tap(withdraw);
    await pumpUi(tester);
    expect(service.withdrawnRequestIds, isEmpty);
    await tester.tap(find.byKey(const ValueKey('confirmDialogConfirm')));
    await pumpUi(tester);
    expect(service.withdrawnRequestIds, ['mine']);
    expect(find.text('Request withdrawn.'), findsOneWidget);
  });
}
