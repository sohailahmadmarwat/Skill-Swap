import 'package:cloud_firestore/cloud_firestore.dart';

enum ScheduledSessionStatus { pending, accepted, declined, cancelled }

class ScheduledSession {
  const ScheduledSession({
    required this.id,
    required this.requestId,
    required this.participantUids,
    required this.proposedByUid,
    required this.startsAt,
    required this.durationMinutes,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.notes,
    this.rescheduledFromSessionId,
  });

  static const minDurationMinutes = 15;
  static const maxDurationMinutes = 240;
  static const maxNotesLength = 500;

  final String id;
  final String requestId;
  final List<String> participantUids;
  final String proposedByUid;
  final DateTime startsAt;
  final int durationMinutes;
  final String? notes;
  final ScheduledSessionStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? rescheduledFromSessionId;

  DateTime get endsAt => startsAt.add(Duration(minutes: durationMinutes));

  /// A proposal nobody accepted before its start time. It can no longer be
  /// accepted, so it is shown as expired instead of pending.
  bool isExpiredAt(DateTime now) =>
      status == ScheduledSessionStatus.pending && !startsAt.isAfter(now);

  /// Pending and still in the future.
  bool isOpenProposalAt(DateTime now) =>
      status == ScheduledSessionStatus.pending && startsAt.isAfter(now);

  bool isCompletedAt(DateTime nowUtc) =>
      status == ScheduledSessionStatus.accepted && !endsAt.isAfter(nowUtc);

  factory ScheduledSession.fromFirestore(String id, Map<String, dynamic> data) {
    String readString(String key, {int maxLength = 1500}) {
      final value = data[key];
      if (value is! String ||
          value.isEmpty ||
          value.trim() != value ||
          value.length > maxLength) {
        throw FormatException(
          'Invalid or missing "$key" in scheduled session.',
        );
      }
      return value;
    }

    DateTime readTimestamp(String key) {
      final value = data[key];
      if (value is Timestamp) return value.toDate().toUtc();
      if (value is DateTime) return value.toUtc();
      throw FormatException('Invalid or missing "$key" in scheduled session.');
    }

    final requestId = readString('requestId');
    final participantValue = data['participantUids'];
    if (participantValue is! List ||
        participantValue.length != 2 ||
        participantValue.any(
          (uid) => uid is! String || uid.isEmpty || uid.length > 128,
        )) {
      throw const FormatException('Invalid session participants.');
    }
    final participantUids = participantValue.cast<String>();
    if (participantUids[0] == participantUids[1]) {
      throw const FormatException('Session participants must be distinct.');
    }

    final proposedByUid = readString('proposedByUid', maxLength: 128);
    if (!participantUids.contains(proposedByUid)) {
      throw const FormatException('Session proposer is not a participant.');
    }

    final startsAt = readTimestamp('startsAt');
    final durationMinutes = data['durationMinutes'];
    if (durationMinutes is! int ||
        durationMinutes < minDurationMinutes ||
        durationMinutes > maxDurationMinutes) {
      throw const FormatException('Invalid session duration.');
    }

    final statusValue = readString('status');
    final status = ScheduledSessionStatus.values.firstWhere(
      (value) => value.name == statusValue,
      orElse: () => throw FormatException(
        'Invalid scheduled session status: $statusValue',
      ),
    );

    String? notes;
    if (data.containsKey('notes')) {
      final value = data['notes'];
      if (value is! String || value.length > maxNotesLength) {
        throw const FormatException('Invalid session notes.');
      }
      notes = value;
    }

    String? rescheduledFromSessionId;
    if (data.containsKey('rescheduledFromSessionId')) {
      rescheduledFromSessionId = readString(
        'rescheduledFromSessionId',
        maxLength: 128,
      );
      if (rescheduledFromSessionId == id ||
          !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(rescheduledFromSessionId)) {
        throw const FormatException('Invalid rescheduled session ID.');
      }
    }

    return ScheduledSession(
      id: id,
      requestId: requestId,
      participantUids: List<String>.unmodifiable(participantUids),
      proposedByUid: proposedByUid,
      startsAt: startsAt,
      durationMinutes: durationMinutes,
      notes: notes,
      status: status,
      createdAt: readTimestamp('createdAt'),
      updatedAt: readTimestamp('updatedAt'),
      rescheduledFromSessionId: rescheduledFromSessionId,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'requestId': requestId,
    'participantUids': participantUids,
    'proposedByUid': proposedByUid,
    'startsAt': Timestamp.fromDate(startsAt.toUtc()),
    'durationMinutes': durationMinutes,
    if (notes != null) 'notes': notes,
    if (rescheduledFromSessionId != null)
      'rescheduledFromSessionId': rescheduledFromSessionId,
    'status': status.name,
    'createdAt': Timestamp.fromDate(createdAt.toUtc()),
    'updatedAt': Timestamp.fromDate(updatedAt.toUtc()),
  };
}
