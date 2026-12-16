import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/scheduled_session.dart';
import 'package:skill_swap/services/session_reminders.dart';

void main() {
  final now = DateTime(2026, 12, 16, 12);

  ScheduledSession session(
    DateTime start, {
    ScheduledSessionStatus status = ScheduledSessionStatus.accepted,
  }) => ScheduledSession(
    id: 's',
    requestId: 'r',
    participantUids: const ['me', 'aisha'],
    proposedByUid: 'me',
    startsAt: start.toUtc(),
    durationMinutes: 45,
    status: status,
    createdAt: now,
    updatedAt: now,
  );

  List<SessionReminder> reminders(List<ScheduledSession> sessions) =>
      SessionReminders.remindersFor(
        sessions,
        now: now,
        partnerName: (_) => 'Aisha',
      );

  test('an accepted session is announced a day and 15 minutes before', () {
    final result = reminders([session(DateTime(2026, 12, 18, 15, 5))]);
    expect(result.map((item) => item.at.toLocal()), [
      DateTime(2026, 12, 17, 15, 5),
      DateTime(2026, 12, 18, 14, 50),
    ]);
    expect(result.first.title, 'Your session with Aisha is tomorrow');
    expect(result.last.title, 'Your session with Aisha starts in 15 minutes');
    expect(result.last.body, contains('At 3:05 PM, for 45 minutes'));
  });

  test('a reminder whose time has passed is skipped', () {
    expect(reminders([session(DateTime(2026, 12, 16, 13))]), hasLength(1));
    expect(reminders([session(DateTime(2026, 12, 16, 12, 10))]), isEmpty);
  });

  test('only accepted sessions are announced', () {
    for (final status in ScheduledSessionStatus.values) {
      expect(
        reminders([session(DateTime(2026, 12, 18, 15), status: status)]),
        hasLength(status == ScheduledSessionStatus.accepted ? 2 : 0),
      );
    }
  });

  test('the partner is the other student', () {
    final item = session(DateTime(2026, 12, 18));
    expect(SessionReminders.partnerOf(item, 'me'), 'aisha');
    expect(SessionReminders.partnerOf(item, 'aisha'), 'me');
  });
}
