import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/account_state.dart';
import 'package:skill_swap/models/conversation.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/swap_request.dart';
import 'package:skill_swap/screens/notifications_screen.dart';
import 'package:skill_swap/services/app_activity.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';

class _FakeAuth implements FirebaseAuth {
  @override
  User? get currentUser => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeService extends CloudFirestoreService {
  _FakeService() : super(auth: _FakeAuth(), firestore: _UnusedFirestore());

  final List<String> calls = [];
  Object? error;

  Future<void> _call(String name) async {
    if (error != null) throw error!;
    calls.add(name);
  }

  @override
  Future<Student?> getPublicProfile(String uid) async => null;

  @override
  Future<void> markNotificationsSeen() async {}

  @override
  Future<void> dismissNotification(String id) => _call('dismiss $id');

  @override
  Future<void> restoreNotification(String id) => _call('restore $id');

  @override
  Future<void> clearNotifications() => _call('clear');
}

SwapRequest _request(String id, DateTime time) => SwapRequest(
  id: id,
  senderUid: 'sender-$id',
  receiverUid: 'me',
  offeredSkill: 'Flutter',
  requestedSkill: 'Piano',
  status: SwapRequestStatus.pending,
  createdAt: time,
  updatedAt: time,
);

void main() {
  final activity = AppActivity.instance;
  final time = DateTime.utc(2026, 1, 2, 9);
  late _FakeService service;

  setUp(() {
    service = _FakeService();
    activity
      ..reset('me')
      ..update(incoming: [_request('a', time), _request('b', time)]);
  });
  tearDown(() => activity.reset(null));

  Finder row(String id) => find.byKey(ValueKey('notification-request-$id'));

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: NotificationsScreen(firestoreService: service)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sliding clears one notification and Undo brings it back', (
    tester,
  ) async {
    await open(tester);
    await tester.drag(row('a'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(row('a'), findsNothing);
    expect(row('b'), findsOneWidget);
    expect(service.calls, ['dismiss request-a']);
    // The request itself is untouched.
    expect(activity.pendingRequests, 2);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(row('a'), findsOneWidget);
    expect(service.calls.last, 'restore request-a');

    await tester.drag(row('b'), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(row('b'), findsNothing);
  });

  testWidgets('a notification that could not be cleared comes back', (
    tester,
  ) async {
    service.error = StateError('offline');
    await open(tester);
    await tester.drag(row('a'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(row('a'), findsOneWidget);
  });

  testWidgets('Clear all empties the list; later ones still appear', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('clearNotificationsButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmDialogConfirm')));
    await tester.pumpAndSettle();
    expect(service.calls, ['clear']);
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('clearNotificationsButton')),
      findsNothing,
    );

    activity.update(
      incoming: [
        _request('a', time),
        _request('c', DateTime.now().add(const Duration(minutes: 1))),
      ],
    );
    await tester.pumpAndSettle();
    expect(row('a'), findsNothing);
    expect(row('c'), findsOneWidget);
  });

  test('the saved state decides what is cleared and deleted', () {
    final chat = Conversation(
      id: 'chat',
      requestId: 'chat',
      participantUids: const ['me', 'other'],
      createdAt: time,
      updatedAt: time,
      unread: const {'me': 3},
    );
    activity.update(conversations: [chat]);
    expect(activity.unreadMessages, 3);

    activity.updateAccountState(
      AccountState.fromFirestore({
        'dismissedNotifications': ['request-a'],
        'clearedChats': {'chat': Timestamp.fromDate(time)},
      }),
    );
    expect(activity.notifications.map((item) => item.id), ['request-b']);
    expect(activity.isChatDeleted(chat), isTrue);
    expect(activity.unreadMessages, 0);

    // Just written on this device: the server time is still missing.
    activity.updateAccountState(
      AccountState.fromFirestore({
        'notificationsClearedAt': null,
        'clearedChats': {'chat': null},
      }),
    );
    expect(activity.notifications, isEmpty);
    expect(activity.isChatDeleted(chat), isTrue);

    activity.updateAccountState(AccountState.fromFirestore(const {}));
    expect(activity.notifications, hasLength(2));
    expect(activity.isChatDeleted(chat), isFalse);
  });
}
