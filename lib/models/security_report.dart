import 'package:cloud_firestore/cloud_firestore.dart';

enum SecurityReportCategory {
  spam,
  harassment,
  fakeProfile,
  inappropriateContent,
  noShow,
  other,
}

extension SecurityReportCategoryX on SecurityReportCategory {
  String get wireValue => switch (this) {
    SecurityReportCategory.spam => 'spam',
    SecurityReportCategory.harassment => 'harassment',
    SecurityReportCategory.fakeProfile => 'fake_profile',
    SecurityReportCategory.inappropriateContent => 'inappropriate_content',
    SecurityReportCategory.noShow => 'no_show',
    SecurityReportCategory.other => 'other',
  };

  String get label => switch (this) {
    SecurityReportCategory.spam => 'Spam',
    SecurityReportCategory.harassment => 'Harassment',
    SecurityReportCategory.fakeProfile => 'Fake Profile',
    SecurityReportCategory.inappropriateContent => 'Inappropriate Content',
    SecurityReportCategory.noShow => 'Session No-Show',
    SecurityReportCategory.other => 'Other',
  };

  static SecurityReportCategory fromWire(String value) =>
      SecurityReportCategory.values.firstWhere(
        (item) => item.wireValue == value,
        orElse: () => throw FormatException('Invalid report category: $value'),
      );
}

enum SecurityReportStatus { open, reviewing, resolved, dismissed }

class SecurityReport {
  const SecurityReport({
    required this.id,
    required this.reporterUid,
    required this.targetUid,
    required this.category,
    required this.reason,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.resolutionNote,
    this.reviewedByUid,
  });

  static const int maxReasonLength = 500;
  static const int maxResolutionNoteLength = 500;

  final String id;
  final String reporterUid;
  final String targetUid;
  final SecurityReportCategory category;
  final String reason;
  final SecurityReportStatus status;
  final String? resolutionNote;
  final String? reviewedByUid;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory SecurityReport.fromFirestore(String id, Map<String, dynamic> data) {
    String readString(String key, {int maxLength = 128}) {
      final value = data[key];
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > maxLength) {
        throw FormatException('Invalid or missing "$key" in security report.');
      }
      return value;
    }

    DateTime readTimestamp(String key) {
      final value = data[key];
      if (value is Timestamp) return value.toDate().toUtc();
      if (value is DateTime) return value.toUtc();
      throw FormatException('Invalid or missing "$key" in security report.');
    }

    final reporterUid = readString('reporterUid');
    final targetUid = readString('targetUid');
    if (reporterUid == targetUid) {
      throw const FormatException('A student cannot report themselves.');
    }

    final category = SecurityReportCategoryX.fromWire(readString('category'));
    final reason = readString('reason', maxLength: maxReasonLength);
    final statusName = readString('status');
    final status = SecurityReportStatus.values.firstWhere(
      (item) => item.name == statusName,
      orElse: () => throw FormatException('Invalid report status: $statusName'),
    );

    String? resolutionNote;
    if (data.containsKey('resolutionNote') && data['resolutionNote'] != null) {
      final value = data['resolutionNote'];
      if (value is! String || value.length > maxResolutionNoteLength) {
        throw const FormatException('Invalid resolutionNote in report.');
      }
      final trimmed = value.trim();
      resolutionNote = trimmed.isEmpty ? null : trimmed;
    }

    String? reviewedByUid;
    if (data.containsKey('reviewedByUid') && data['reviewedByUid'] != null) {
      reviewedByUid = readString('reviewedByUid');
    }

    return SecurityReport(
      id: id,
      reporterUid: reporterUid,
      targetUid: targetUid,
      category: category,
      reason: reason,
      status: status,
      resolutionNote: resolutionNote,
      reviewedByUid: reviewedByUid,
      createdAt: readTimestamp('createdAt'),
      updatedAt: readTimestamp('updatedAt'),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'reporterUid': reporterUid,
    'targetUid': targetUid,
    'category': category.wireValue,
    'reason': reason,
    'status': status.name,
    if (resolutionNote != null) 'resolutionNote': resolutionNote,
    if (reviewedByUid != null) 'reviewedByUid': reviewedByUid,
    'createdAt': Timestamp.fromDate(createdAt.toUtc()),
    'updatedAt': Timestamp.fromDate(updatedAt.toUtc()),
  };
}

class UserSuspension {
  const UserSuspension({
    required this.uid,
    required this.reason,
    required this.suspendedByUid,
    required this.createdAt,
  });

  static const int maxReasonLength = 500;

  final String uid;
  final String reason;
  final String suspendedByUid;
  final DateTime createdAt;

  factory UserSuspension.fromFirestore(String uid, Map<String, dynamic> data) {
    final reason = data['reason'];
    final suspendedByUid = data['suspendedByUid'];
    final createdAt = data['createdAt'];
    if (reason is! String ||
        reason.trim().isEmpty ||
        reason.length > maxReasonLength) {
      throw const FormatException('Invalid suspension reason.');
    }
    if (suspendedByUid is! String ||
        suspendedByUid.trim().isEmpty ||
        suspendedByUid.length > 128) {
      throw const FormatException('Invalid suspendedByUid.');
    }
    final timestamp = switch (createdAt) {
      Timestamp value => value.toDate().toUtc(),
      DateTime value => value.toUtc(),
      _ => throw const FormatException('Invalid suspension createdAt.'),
    };
    return UserSuspension(
      uid: uid,
      reason: reason.trim(),
      suspendedByUid: suspendedByUid,
      createdAt: timestamp,
    );
  }
}

class AdminAuditLog {
  const AdminAuditLog({
    required this.id,
    required this.actorUid,
    required this.action,
    required this.targetId,
    required this.details,
    required this.createdAt,
  });

  static const int maxDetailsLength = 500;

  final String id;
  final String actorUid;
  final String action;
  final String targetId;
  final String details;
  final DateTime createdAt;

  factory AdminAuditLog.fromFirestore(String id, Map<String, dynamic> data) {
    String readString(String key, {int maxLength = 128}) {
      final value = data[key];
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > maxLength) {
        throw FormatException('Invalid or missing "$key" in audit log.');
      }
      return value;
    }

    final createdAt = switch (data['createdAt']) {
      Timestamp value => value.toDate().toUtc(),
      DateTime value => value.toUtc(),
      _ => throw const FormatException('Invalid or missing audit createdAt.'),
    };

    return AdminAuditLog(
      id: id,
      actorUid: readString('actorUid'),
      action: readString('action', maxLength: 64),
      targetId: readString('targetId', maxLength: 256),
      details: readString('details', maxLength: maxDetailsLength),
      createdAt: createdAt,
    );
  }
}
