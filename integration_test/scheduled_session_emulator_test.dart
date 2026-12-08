import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:skill_swap/models/scheduled_session.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';

Matcher _throwsErrorContaining(String message) =>
    throwsA(predicate((Object error) => error.toString().contains(message)));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Flutter service retries idempotently and replaces accepted sessions atomically',
    (tester) async {
      final app = await Firebase.initializeApp(
        name: 'schedule-emulator-${DateTime.now().microsecondsSinceEpoch}',
        options: const FirebaseOptions(
          apiKey: 'fake-api-key',
          appId: '1:1234567890:web:scheduleemulator',
          messagingSenderId: '1234567890',
          projectId: 'demo-skillswap',
          authDomain: 'demo-skillswap.firebaseapp.com',
        ),
      );
      final auth = FirebaseAuth.instanceFor(app: app);
      final firestore = FirebaseFirestore.instanceFor(app: app);
      await auth.useAuthEmulator('127.0.0.1', 9099);
      firestore.useFirestoreEmulator('127.0.0.1', 8180);
      firestore.settings = const Settings(persistenceEnabled: false);
      final service = CloudFirestoreService(auth: auth, firestore: firestore);

      try {
        final emailA =
            'session-a-${DateTime.now().microsecondsSinceEpoch}'
            '@example.test';
        final emailB =
            'session-b-${DateTime.now().microsecondsSinceEpoch}'
            '@example.test';
        const password = 'emulator-password-123';
        final userA = (await auth.createUserWithEmailAndPassword(
          email: emailA,
          password: password,
        )).user!;
        await service.createUserProfile(
          userA.uid,
          Student(
            id: userA.uid,
            name: 'Session Student A',
            department: 'Engineering',
            teaches: 'Dart',
            wants: 'Design',
            rating: 0,
            teachSkills: const ['Dart'],
            learnSkills: const ['Design'],
          ),
          email: emailA,
        );

        await auth.signOut();
        final userB = (await auth.createUserWithEmailAndPassword(
          email: emailB,
          password: password,
        )).user!;
        await service.createUserProfile(
          userB.uid,
          Student(
            id: userB.uid,
            name: 'Session Student B',
            department: 'Design',
            teaches: 'Design',
            wants: 'Dart',
            rating: 0,
            teachSkills: const ['Design'],
            learnSkills: const ['Dart'],
          ),
          email: emailB,
        );

        await auth.signOut();
        await auth.signInWithEmailAndPassword(
          email: emailA,
          password: password,
        );
        final requestId = await service.createSwapRequest(
          receiverUid: userB.uid,
          offeredSkill: 'Dart',
          requestedSkill: 'Design',
        );

        await auth.signOut();
        await auth.signInWithEmailAndPassword(
          email: emailB,
          password: password,
        );
        await service.acceptSwapRequest(requestId);

        await auth.signOut();
        await auth.signInWithEmailAndPassword(
          email: emailA,
          password: password,
        );
        final firstOperationId = service.newScheduledSessionOperationId();
        final firstStart = DateTime.now().toUtc().add(const Duration(days: 3));

        try {
          final committedId = await service.proposeScheduledSession(
            requestId: requestId,
            operationId: firstOperationId,
            startsAt: firstStart,
            durationMinutes: 60,
            notes: 'Initial session.',
          );
          expect(committedId, firstOperationId);
          throw TimeoutException('Simulated lost client acknowledgement.');
        } on TimeoutException {
          // The write is committed; retry with the same operation ID below.
        }

        final retriedId = await service.proposeScheduledSession(
          requestId: requestId,
          operationId: firstOperationId,
          startsAt: firstStart,
          durationMinutes: 60,
          notes: 'Initial session.',
        );
        expect(retriedId, firstOperationId);
        final initialSessions = await firestore
            .collection('scheduledSessions')
            .where('participantUids', arrayContains: userA.uid)
            .get();
        expect(
          initialSessions.docs.where((doc) => doc.id == firstOperationId),
          hasLength(1),
        );

        await expectLater(
          service.proposeScheduledSession(
            requestId: requestId,
            operationId: firstOperationId,
            startsAt: firstStart.add(const Duration(hours: 1)),
            durationMinutes: 60,
            notes: 'Initial session.',
          ),
          _throwsErrorContaining(
            'This operation ID is already associated with a different proposal.',
          ),
        );
        final unchangedInitial = await firestore
            .collection('scheduledSessions')
            .doc(firstOperationId)
            .get();
        expect(
          (unchangedInitial.data()!['startsAt'] as Timestamp)
              .toDate()
              .isAtSameMomentAs(firstStart),
          isTrue,
        );

        await auth.signOut();
        await auth.signInWithEmailAndPassword(
          email: emailB,
          password: password,
        );
        await service.acceptScheduledSession(firstOperationId);
        expect(
          ScheduledSession.fromFirestore(
            firstOperationId,
            (await firestore
                    .collection('scheduledSessions')
                    .doc(firstOperationId)
                    .get())
                .data()!,
          ).status,
          ScheduledSessionStatus.accepted,
        );

        await auth.signOut();
        await auth.signInWithEmailAndPassword(
          email: emailA,
          password: password,
        );
        final replacementOperationId = service.newScheduledSessionOperationId();
        expect(replacementOperationId, isNot(firstOperationId));
        final replacementId = await service.proposeScheduledSession(
          requestId: requestId,
          operationId: replacementOperationId,
          startsAt: DateTime.now().toUtc().add(const Duration(days: 4)),
          durationMinutes: 90,
          notes: 'Replacement session.',
          rescheduledFromSessionId: firstOperationId,
        );

        await expectLater(
          service.acceptScheduledSession(replacementId),
          _throwsErrorContaining(
            'Only the other participant can accept a proposal.',
          ),
        );
        final oldBeforeValidAcceptance = await firestore
            .collection('scheduledSessions')
            .doc(firstOperationId)
            .get();
        expect(
          oldBeforeValidAcceptance.data()!['status'],
          ScheduledSessionStatus.accepted.name,
        );

        await auth.signOut();
        await auth.signInWithEmailAndPassword(
          email: emailB,
          password: password,
        );
        await service.acceptScheduledSession(replacementId);

        final oldSession = await firestore
            .collection('scheduledSessions')
            .doc(firstOperationId)
            .get();
        final replacementSession = await firestore
            .collection('scheduledSessions')
            .doc(replacementId)
            .get();
        expect(
          oldSession.data()!['status'],
          ScheduledSessionStatus.cancelled.name,
        );
        expect(
          replacementSession.data()!['status'],
          ScheduledSessionStatus.accepted.name,
        );
      } finally {
        await auth.signOut();
        await app.delete();
      }
    },
  );
}
