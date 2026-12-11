import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/scheduled_session.dart';
import 'package:skill_swap/models/security_report.dart';
import 'package:skill_swap/models/session_rating.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/models/swap_request.dart';
import 'package:skill_swap/screens/admin_dashboard_screen.dart';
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

class _FakeAdminService extends CloudFirestoreService {
  _FakeAdminService({required this.isAdmin})
    : super(
        auth: _FakeAuth(_FakeUser('admin-uid')),
        firestore: _UnusedFirestore(),
      );

  final bool isAdmin;
  bool watchedAdminStreams = false;

  final profiles = StreamController<List<Student>>.broadcast();
  final reports = StreamController<List<SecurityReport>>.broadcast();
  final suspensions = StreamController<List<UserSuspension>>.broadcast();
  final auditLogs = StreamController<List<AdminAuditLog>>.broadcast();
  final ratings = StreamController<List<SessionRating>>.broadcast();
  final requests = StreamController<List<SwapRequest>>.broadcast();
  final sessions = StreamController<List<ScheduledSession>>.broadcast();

  @override
  String? get currentUserUid => 'admin-uid';

  @override
  Future<bool> isCurrentUserAdmin() async => isAdmin;

  @override
  Stream<List<Student>> watchPublicProfiles() {
    watchedAdminStreams = true;
    return profiles.stream;
  }

  @override
  Stream<List<SecurityReport>> watchAllReports() {
    watchedAdminStreams = true;
    return reports.stream;
  }

  @override
  Stream<List<UserSuspension>> watchAllSuspensions() => suspensions.stream;

  @override
  Stream<List<AdminAuditLog>> watchAuditLogs() => auditLogs.stream;

  @override
  Stream<List<SessionRating>> watchAllSessionRatings() => ratings.stream;

  @override
  Stream<List<SwapRequest>> watchAllSwapRequestsForAdmin() => requests.stream;

  @override
  Stream<List<ScheduledSession>> watchAllScheduledSessionsForAdmin() =>
      sessions.stream;

  Future<void> close() async {
    await profiles.close();
    await reports.close();
    await suspensions.close();
    await auditLogs.close();
    await ratings.close();
    await requests.close();
    await sessions.close();
  }
}

void main() {
  final now = DateTime.utc(2026, 4, 1, 12);

  group('Security models & validation', () {
    test('SecurityReport round-trips and rejects self-report', () {
      final report = SecurityReport(
        id: 'rep-1',
        reporterUid: 'uid-a',
        targetUid: 'uid-b',
        category: SecurityReportCategory.spam,
        reason: 'Repeated spam links in chat.',
        status: SecurityReportStatus.open,
        createdAt: now,
        updatedAt: now,
      );
      final restored = SecurityReport.fromFirestore(
        report.id,
        report.toFirestore(),
      );
      expect(restored.category, SecurityReportCategory.spam);
      expect(restored.reason, 'Repeated spam links in chat.');

      expect(
        () => SecurityReport.fromFirestore('rep-2', {
          ...report.toFirestore(),
          'targetUid': 'uid-a',
        }),
        throwsFormatException,
      );
    });

    test(
      'submitSecurityReport validates target and reason before Firestore',
      () {
        final service = CloudFirestoreService(
          auth: _FakeAuth(_FakeUser('uid-a')),
          firestore: _UnusedFirestore(),
        );

        expect(
          () => service.submitSecurityReport(
            targetUid: 'uid-a',
            category: SecurityReportCategory.spam,
            reason: 'Self report',
          ),
          throwsArgumentError,
        );
        expect(
          () => service.submitSecurityReport(
            targetUid: 'uid-b',
            category: SecurityReportCategory.spam,
            reason: '   ',
          ),
          throwsArgumentError,
        );
      },
    );
  });

  group('AdminDashboardScreen', () {
    testWidgets('blocks non-admins and never opens admin streams', (
      tester,
    ) async {
      final service = _FakeAdminService(isAdmin: false);
      addTearDown(service.close);

      await tester.pumpWidget(
        MaterialApp(home: AdminDashboardScreen(firestoreService: service)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Admin Access Restricted'), findsOneWidget);
      expect(service.watchedAdminStreams, isFalse);
    });

    testWidgets(
      'renders Overview, Reports, and Users tabs for verified admin',
      (tester) async {
        final service = _FakeAdminService(isAdmin: true);
        addTearDown(service.close);

        await tester.pumpWidget(
          MaterialApp(home: AdminDashboardScreen(firestoreService: service)),
        );
        await tester.pumpAndSettle();

        service.profiles.add(const [
          Student(
            id: 'student-1',
            name: 'Reported Peer',
            department: 'CS',
            teaches: 'Dart',
            wants: 'Figma',
            rating: 0,
          ),
        ]);
        service.reports.add([
          SecurityReport(
            id: 'rep-1',
            reporterUid: 'student-2',
            targetUid: 'student-1',
            category: SecurityReportCategory.harassment,
            reason: 'Disrespectful messages during swap.',
            status: SecurityReportStatus.open,
            createdAt: now,
            updatedAt: now,
          ),
        ]);
        service.suspensions.add(const []);
        service.auditLogs.add(const []);
        service.ratings.add(const []);
        service.requests.add(const []);
        service.sessions.add(const []);
        await tester.pumpAndSettle();

        expect(find.text('Active Platform Security Controls'), findsOneWidget);
        expect(find.text('Reports (1)'), findsOneWidget);

        await tester.tap(find.text('Reports (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Target: Reported Peer'), findsOneWidget);
        expect(
          find.text('Disrespectful messages during swap.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Users (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Reported Peer'), findsOneWidget);
        expect(find.text('ACTIVE'), findsOneWidget);
      },
    );
  });
}
