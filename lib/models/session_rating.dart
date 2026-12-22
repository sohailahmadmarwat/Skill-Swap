import 'package:cloud_firestore/cloud_firestore.dart';

class SessionRating {
  const SessionRating({
    required this.id,
    required this.sessionId,
    required this.requestId,
    required this.reviewerUid,
    required this.revieweeUid,
    required this.rating,
    required this.createdAt,
    this.comment,
  });

  static const int minRating = 1;
  static const int maxRating = 5;
  static const int maxCommentLength = 500;
  static const String swapSessionPrefix = 'swap_';

  static String documentId(String sessionId, String reviewerUid) =>
      '${sessionId}_$reviewerUid';

  static String swapSessionId(String requestId) =>
      '$swapSessionPrefix$requestId';

  static String swapDocumentId(String requestId, String reviewerUid) =>
      documentId(swapSessionId(requestId), reviewerUid);

  final String id;
  final String sessionId;
  final String requestId;
  final String reviewerUid;
  final String revieweeUid;
  final int rating;
  final String? comment;
  final DateTime createdAt;

  bool get isSwapRating => sessionId == swapSessionId(requestId);

  factory SessionRating.fromFirestore(String id, Map<String, dynamic> data) {
    String readString(String key, {int maxLength = 128}) {
      final value = data[key];
      if (value is! String ||
          value.isEmpty ||
          value.trim() != value ||
          value.length > maxLength) {
        throw FormatException('Invalid or missing "$key" in session rating.');
      }
      return value;
    }

    final sessionId = readString('sessionId');
    final requestId = readString('requestId');
    final reviewerUid = readString('reviewerUid');
    final revieweeUid = readString('revieweeUid');
    if (reviewerUid == revieweeUid) {
      throw const FormatException('A student cannot rate themselves.');
    }
    if (id != documentId(sessionId, reviewerUid)) {
      throw const FormatException('Invalid session rating document ID.');
    }

    final ratingValue = data['rating'];
    if (ratingValue is! int ||
        ratingValue < minRating ||
        ratingValue > maxRating) {
      throw const FormatException('Rating must be an integer from 1 to 5.');
    }

    String? comment;
    if (data.containsKey('comment')) {
      final value = data['comment'];
      if (value is! String || value.length > maxCommentLength) {
        throw const FormatException('Invalid comment in session rating.');
      }
      final trimmed = value.trim();
      comment = trimmed.isEmpty ? null : trimmed;
    }

    final timestamp = data['createdAt'];
    final createdAt = switch (timestamp) {
      Timestamp value => value.toDate().toUtc(),
      DateTime value => value.toUtc(),
      _ => throw const FormatException(
        'Invalid or missing "createdAt" in session rating.',
      ),
    };

    return SessionRating(
      id: id,
      sessionId: sessionId,
      requestId: requestId,
      reviewerUid: reviewerUid,
      revieweeUid: revieweeUid,
      rating: ratingValue,
      comment: comment,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'sessionId': sessionId,
    'requestId': requestId,
    'reviewerUid': reviewerUid,
    'revieweeUid': revieweeUid,
    'rating': rating,
    if (comment != null && comment!.isNotEmpty) 'comment': comment,
    'createdAt': Timestamp.fromDate(createdAt.toUtc()),
  };
}

class RatingSummary {
  const RatingSummary({required this.average, required this.count});

  final double average;
  final int count;

  factory RatingSummary.fromRatings(Iterable<SessionRating> ratings) {
    var total = 0;
    var count = 0;
    for (final item in ratings) {
      total += item.rating;
      count++;
    }
    if (count == 0) {
      return const RatingSummary(average: 0, count: 0);
    }
    return RatingSummary(average: total / count, count: count);
  }

  String get formattedAverage =>
      count == 0 ? 'New' : average.toStringAsFixed(1);
}
