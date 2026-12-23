import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, listEquals, visibleForTesting;

import '../models/account_state.dart';
import '../models/chat_attachment.dart';
import '../models/conversation.dart';
import '../models/message.dart';
import '../models/scheduled_session.dart';
import '../models/security_report.dart';
import '../models/session_rating.dart';
import '../models/student.dart';
import '../models/swap_request.dart';
import '../utils/skill_names.dart';
import 'presence.dart';
import 'push_sender.dart';

class LegacyProfileMigrationPlan {
  LegacyProfileMigrationPlan(
    String uid,
    Map<String, dynamic> legacyData, {
    String? storageBucket,
    String? storageProjectId,
  }) : profile = Student.fromFirestore(
         uid,
         legacyData,
         storageBucket: storageBucket,
         storageProjectId: storageProjectId,
         requireOwnedStorageUrls: true,
       );

  final Student profile;

  @visibleForTesting
  static const fieldsToClear = [
    'name',
    'displayName',
    'department',
    'teaches',
    'wants',
    'teachSkills',
    'learnSkills',
    'bio',
    'image',
    'photoPath',
  ];

  Map<String, dynamic> get publicProfileData => profile.toFirestore();

  Map<String, dynamic> get privateFieldDeletions => {
    for (final field in fieldsToClear) field: FieldValue.delete(),
  };
}

class CloudFirestoreService {
  CloudFirestoreService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  String? get currentUserUid => _auth.currentUser?.uid;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  CollectionReference<Map<String, dynamic>> get _publicProfiles =>
      _firestore.collection('publicProfiles');

  CollectionReference<Map<String, dynamic>> get _swapRequests =>
      _firestore.collection('swapRequests');

  CollectionReference<Map<String, dynamic>> get _conversations =>
      _firestore.collection('conversations');

  CollectionReference<Map<String, dynamic>> get _scheduledSessions =>
      _firestore.collection('scheduledSessions');

  CollectionReference<Map<String, dynamic>> get _sessionRatings =>
      _firestore.collection('sessionRatings');

  CollectionReference<Map<String, dynamic>> get _admins =>
      _firestore.collection('admins');

  CollectionReference<Map<String, dynamic>> get _suspendedUsers =>
      _firestore.collection('suspendedUsers');

  CollectionReference<Map<String, dynamic>> get _reports =>
      _firestore.collection('reports');

  CollectionReference<Map<String, dynamic>> get _auditLogs =>
      _firestore.collection('auditLogs');

  String newScheduledSessionOperationId() => _scheduledSessions.doc().id;

  String _requireAuthenticatedUid() {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw StateError('An authenticated user is required.');
    }
    return uid;
  }

  String _validatedDocumentId(String value, String name) {
    if (value.isEmpty ||
        value.trim() != value ||
        value.contains('/') ||
        value.length > 1500) {
      throw ArgumentError.value(
        value,
        name,
        'Must be a non-empty Firestore document ID.',
      );
    }
    return value;
  }

  List<String> _readProfileSkills(Map<String, dynamic> data, String field) {
    final value = cleanStoredSkillNames(data[field]);
    return value.take(20).toList(growable: false);
  }

  List<String> _readProfileSkillKeys(Map<String, dynamic> data, String field) =>
      cleanStoredSkillKeys(data[field]).take(20).toList(growable: false);

  bool _skillKeysMatchLabels(List<String> skills, List<String> keys) {
    final labelKeys = skillNameKeys(skills);
    return labelKeys.length == keys.length &&
        labelKeys.toSet().containsAll(keys);
  }

  Stream<List<SwapRequest>> _watchRequests(Query<Map<String, dynamic>> query) =>
      query.snapshots().map((snapshot) {
        final requests = snapshot.docs
            .map(
              (document) =>
                  SwapRequest.fromFirestore(document.id, document.data()),
            )
            .toList();
        requests.sort(
          (first, second) => second.createdAt.compareTo(first.createdAt),
        );
        return List<SwapRequest>.unmodifiable(requests);
      });

  DocumentReference<Map<String, dynamic>> _requestPair(
    String first,
    String second,
  ) => _firestore
      .collection('requestPairs')
      .doc(([first, second]..sort()).join('_'));

  Stream<List<SwapRequest>> watchIncomingRequests() {
    final uid = _requireAuthenticatedUid();
    return _watchRequests(_swapRequests.where('receiverUid', isEqualTo: uid));
  }

  Stream<List<SwapRequest>> watchOutgoingRequests() {
    final uid = _requireAuthenticatedUid();
    return _watchRequests(_swapRequests.where('senderUid', isEqualTo: uid));
  }

  /// Security rules allow one open request between two students, whoever sent
  /// it, through their shared pair record.
  Future<String> createSwapRequest({
    required String receiverUid,
    required String offeredSkill,
    required String requestedSkill,
    String? message,
  }) async {
    final senderUid = _requireAuthenticatedUid();
    final cleanReceiverUid = receiverUid.trim();
    final cleanOfferedSkill = cleanSkillName(offeredSkill);
    final cleanRequestedSkill = cleanSkillName(requestedSkill);
    final offeredSkillKey = skillNameKey(cleanOfferedSkill);
    final requestedSkillKey = skillNameKey(cleanRequestedSkill);
    final cleanMessage = message?.trim();

    if (cleanReceiverUid.isEmpty) {
      throw ArgumentError.value(
        receiverUid,
        'receiverUid',
        'Must not be empty.',
      );
    }
    if (senderUid == cleanReceiverUid) {
      throw ArgumentError.value(
        receiverUid,
        'receiverUid',
        'A student cannot send a request to themselves.',
      );
    }
    if (cleanOfferedSkill.isEmpty || cleanRequestedSkill.isEmpty) {
      throw ArgumentError('Both exchanged skills are required.');
    }
    if (cleanMessage != null && cleanMessage.length > 500) {
      throw ArgumentError.value(
        message,
        'message',
        'Must be 500 characters or fewer.',
      );
    }

    // Requests from before pair records existed are only found by looking.
    final bothDirections = await Future.wait([
      for (final (from, to) in [
        (senderUid, cleanReceiverUid),
        (cleanReceiverUid, senderUid),
      ])
        _swapRequests
            .where('senderUid', isEqualTo: from)
            .where('receiverUid', isEqualTo: to)
            .get(),
    ]);
    for (final earlier in bothDirections) {
      for (final document in earlier.docs) {
        _refuseIfOpen(document.data());
      }
    }

    final senderProfile = _publicProfiles.doc(senderUid);
    final receiverProfile = _publicProfiles.doc(cleanReceiverUid);
    final requestDocument = _swapRequests.doc();
    final pairDocument = _requestPair(senderUid, cleanReceiverUid);

    await _firestore.runTransaction<void>((transaction) async {
      final pair = await transaction.get(pairDocument);
      final openId = pair.data()?['requestId'];
      if (openId is String) {
        final open = await transaction.get(_swapRequests.doc(openId));
        _refuseIfOpen(open.data());
      }
      final senderSnapshot = await transaction.get(senderProfile);
      final receiverSnapshot = await transaction.get(receiverProfile);
      final senderData = senderSnapshot.data();
      final receiverData = receiverSnapshot.data();
      if (!senderSnapshot.exists || senderData == null) {
        throw StateError('The sender public profile does not exist.');
      }
      if (!receiverSnapshot.exists || receiverData == null) {
        throw StateError('The receiver public profile does not exist.');
      }

      final senderTeachSkills = _readProfileSkills(senderData, 'teachSkills');
      final senderLearnSkills = _readProfileSkills(senderData, 'learnSkills');
      final receiverTeachSkills = _readProfileSkills(
        receiverData,
        'teachSkills',
      );
      final receiverLearnSkills = _readProfileSkills(
        receiverData,
        'learnSkills',
      );
      final senderTeachKeys = _readProfileSkillKeys(
        senderData,
        'teachSkillKeys',
      );
      final senderLearnKeys = _readProfileSkillKeys(
        senderData,
        'learnSkillKeys',
      );
      final receiverTeachKeys = _readProfileSkillKeys(
        receiverData,
        'teachSkillKeys',
      );
      final receiverLearnKeys = _readProfileSkillKeys(
        receiverData,
        'learnSkillKeys',
      );
      if (!_skillKeysMatchLabels(senderTeachSkills, senderTeachKeys) ||
          !_skillKeysMatchLabels(senderLearnSkills, senderLearnKeys) ||
          !_skillKeysMatchLabels(receiverTeachSkills, receiverTeachKeys) ||
          !_skillKeysMatchLabels(receiverLearnSkills, receiverLearnKeys)) {
        throw StateError(
          'A profile must be saved to refresh its skill matching.',
        );
      }
      if (!senderTeachKeys.contains(offeredSkillKey) ||
          !senderLearnKeys.contains(requestedSkillKey) ||
          !receiverTeachKeys.contains(requestedSkillKey) ||
          !receiverLearnKeys.contains(offeredSkillKey)) {
        throw ArgumentError(
          "The requested exchange does not match both students' public skills.",
        );
      }

      transaction.set(requestDocument, {
        'senderUid': senderUid,
        'receiverUid': cleanReceiverUid,
        'offeredSkill': cleanOfferedSkill,
        'requestedSkill': cleanRequestedSkill,
        'offeredSkillKey': offeredSkillKey,
        'requestedSkillKey': requestedSkillKey,
        if (cleanMessage != null && cleanMessage.isNotEmpty)
          'message': cleanMessage,
        'status': SwapRequestStatus.pending.name,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(pairDocument, {
        'requestId': requestDocument.id,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    PushSender.report('request', requestDocument.id);
    return requestDocument.id;
  }

  static void _refuseIfOpen(Map<String, dynamic>? request) {
    switch (request?['status']) {
      case 'pending':
        throw StateError('A pending swap request already exists.');
      case 'accepted':
        throw StateError('You are already connected with this student.');
    }
  }

  Future<void> acceptSwapRequest(String requestId) async {
    await _updateSwapRequestStatus(requestId, SwapRequestStatus.accepted);
    PushSender.report('request_answered', requestId);
  }

  Future<void> rejectSwapRequest(String requestId) async {
    await _updateSwapRequestStatus(requestId, SwapRequestStatus.rejected);
    PushSender.report('request_answered', requestId);
  }

  /// Removes a request the current user sent, while it is still unanswered.
  Future<void> withdrawSwapRequest(String requestId) async {
    final uid = _requireAuthenticatedUid();
    final document = _swapRequests.doc(
      _validatedDocumentId(requestId, 'requestId'),
    );
    await _firestore.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(document);
      final data = snapshot.data();
      if (!snapshot.exists || data == null) {
        throw StateError('The swap request does not exist.');
      }
      final request = SwapRequest.fromFirestore(snapshot.id, data);
      if (request.senderUid != uid) {
        throw StateError('Only the sender can withdraw a request.');
      }
      if (request.status != SwapRequestStatus.pending) {
        throw StateError('Only pending swap requests can be withdrawn.');
      }
      transaction.delete(document);
    });
  }

  CollectionReference<Map<String, dynamic>> _blockedUsers(String uid) =>
      _users.doc(uid).collection('blockedUsers');

  Future<Set<String>> getBlockedUserIds() async {
    final uid = _requireAuthenticatedUid();
    final snapshot = await _blockedUsers(uid).get();
    return snapshot.docs.map((document) => document.id).toSet();
  }

  /// Security rules stop requests, messages and sessions between two students
  /// as soon as either one has blocked the other.
  Future<void> blockUser(String targetUid) async {
    final uid = _requireAuthenticatedUid();
    final target = _validatedDocumentId(targetUid, 'targetUid');
    if (target == uid) throw ArgumentError('You cannot block yourself.');
    final document = _blockedUsers(uid).doc(target);
    if ((await document.get()).exists) return;
    await document.set({'createdAt': FieldValue.serverTimestamp()});
  }

  Future<void> unblockUser(String targetUid) async {
    final uid = _requireAuthenticatedUid();
    await _blockedUsers(
      uid,
    ).doc(_validatedDocumentId(targetUid, 'targetUid')).delete();
  }

  /// Closes everything that still involves other students, then erases the
  /// profile and private record. Chats, past sessions and ratings belong to
  /// both students, so they stay but no longer show a name or photo.
  Future<void> deleteCurrentUserData() async {
    final uid = _requireAuthenticatedUid();

    final outgoing = await _swapRequests
        .where('senderUid', isEqualTo: uid)
        .get();
    for (final document in outgoing.docs) {
      if (document.data()['status'] == SwapRequestStatus.pending.name) {
        await withdrawSwapRequest(document.id);
      }
    }
    final incoming = await _swapRequests
        .where('receiverUid', isEqualTo: uid)
        .get();
    for (final document in incoming.docs) {
      if (document.data()['status'] == SwapRequestStatus.pending.name) {
        await rejectSwapRequest(document.id);
      }
    }

    final sessions = await _scheduledSessions
        .where('participantUids', arrayContains: uid)
        .get();
    final now = DateTime.now().toUtc();
    for (final document in sessions.docs) {
      final session = ScheduledSession.fromFirestore(
        document.id,
        document.data(),
      );
      if (session.status == ScheduledSessionStatus.pending) {
        await declineScheduledSession(session.id);
      } else if (session.status == ScheduledSessionStatus.accepted &&
          session.startsAt.isAfter(now)) {
        await cancelScheduledSession(session.id);
      }
    }

    final blocked = await _blockedUsers(uid).get();
    final devices = await _users.doc(uid).collection('devices').get();
    for (final document in [...blocked.docs, ...devices.docs]) {
      await document.reference.delete();
    }
    final batch = _firestore.batch()
      ..delete(_publicProfiles.doc(uid))
      ..delete(_presence(uid))
      ..delete(_users.doc(uid));
    await batch.commit();
  }

  Future<void> _updateSwapRequestStatus(
    String requestId,
    SwapRequestStatus status,
  ) async {
    final uid = _requireAuthenticatedUid();
    if (requestId.trim().isEmpty) {
      throw ArgumentError.value(requestId, 'requestId', 'Must not be empty.');
    }

    final requestDocument = _swapRequests.doc(requestId);
    await _firestore.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(requestDocument);
      final data = snapshot.data();
      if (!snapshot.exists || data == null) {
        throw StateError('The swap request does not exist.');
      }

      final request = SwapRequest.fromFirestore(snapshot.id, data);
      if (request.receiverUid != uid) {
        throw StateError('Only the request receiver can respond.');
      }
      if (request.status != SwapRequestStatus.pending) {
        throw StateError('Only pending swap requests can be answered.');
      }

      transaction.update(requestDocument, {
        'status': status.name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<SwapRequest> getAcceptedSwapRequestForScheduling(
    String requestId,
  ) async {
    final uid = _requireAuthenticatedUid();
    final validatedRequestId = _validatedDocumentId(requestId, 'requestId');
    final snapshot = await _swapRequests.doc(validatedRequestId).get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null) {
      throw StateError('The swap request does not exist.');
    }

    return _acceptedSwapRequestFromData(snapshot.id, data, uid);
  }

  SwapRequest _acceptedSwapRequestFromData(
    String requestId,
    Map<String, dynamic> data,
    String uid,
  ) {
    final request = SwapRequest.fromFirestore(requestId, data);
    if (request.status != SwapRequestStatus.accepted) {
      throw StateError('Sessions are available only for accepted requests.');
    }
    if (request.senderUid != uid && request.receiverUid != uid) {
      throw StateError('Only swap request participants can manage sessions.');
    }
    return request;
  }

  void _verifySessionMatchesRequest(
    ScheduledSession session,
    SwapRequest request,
  ) {
    if (session.requestId != request.id ||
        !listEquals(session.participantUids, [
          request.senderUid,
          request.receiverUid,
        ])) {
      throw StateError('The scheduled session does not match its request.');
    }
  }

  Future<String> proposeScheduledSession({
    required String requestId,
    required String operationId,
    required DateTime startsAt,
    required int durationMinutes,
    String? notes,
    String? rescheduledFromSessionId,
  }) async {
    final uid = _requireAuthenticatedUid();
    final validatedRequestId = _validatedDocumentId(requestId, 'requestId');
    final validatedOperationId = _validatedDocumentId(
      operationId,
      'operationId',
    );
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(validatedOperationId)) {
      throw ArgumentError.value(
        operationId,
        'operationId',
        'Must be a valid session operation ID.',
      );
    }
    final cleanNotes = notes?.trim();
    final startsAtUtc = startsAt.toUtc();
    if (!startsAtUtc.isAfter(DateTime.now().toUtc())) {
      throw ArgumentError.value(
        startsAt,
        'startsAt',
        'A session must start in the future.',
      );
    }
    if (durationMinutes < ScheduledSession.minDurationMinutes ||
        durationMinutes > ScheduledSession.maxDurationMinutes) {
      throw ArgumentError.value(
        durationMinutes,
        'durationMinutes',
        'Duration must be between '
            '${ScheduledSession.minDurationMinutes} and '
            '${ScheduledSession.maxDurationMinutes} minutes.',
      );
    }
    if (cleanNotes != null &&
        cleanNotes.length > ScheduledSession.maxNotesLength) {
      throw ArgumentError.value(
        notes,
        'notes',
        'Notes must be ${ScheduledSession.maxNotesLength} characters or fewer.',
      );
    }

    String? validatedRescheduledFromId;
    if (rescheduledFromSessionId != null) {
      validatedRescheduledFromId = _validatedDocumentId(
        rescheduledFromSessionId,
        'rescheduledFromSessionId',
      );
      if (!RegExp(
        r'^[A-Za-z0-9_-]{1,128}$',
      ).hasMatch(validatedRescheduledFromId)) {
        throw ArgumentError.value(
          rescheduledFromSessionId,
          'rescheduledFromSessionId',
          'Must be a valid session document ID.',
        );
      }
    }

    final requestDocument = _swapRequests.doc(validatedRequestId);
    final sessionDocument = _scheduledSessions.doc(validatedOperationId);
    final existingOperation = await _findScheduledSessionOperation(
      validatedOperationId,
      uid,
    );

    try {
      await _firestore.runTransaction<void>((transaction) async {
        final requestSnapshot = await transaction.get(requestDocument);
        final requestData = requestSnapshot.data();
        if (!requestSnapshot.exists || requestData == null) {
          throw StateError('The swap request does not exist.');
        }
        final request = _acceptedSwapRequestFromData(
          requestSnapshot.id,
          requestData,
          uid,
        );

        if (existingOperation != null) {
          _verifyScheduledSessionOperation(
            existingOperation,
            request: request,
            uid: uid,
            startsAt: startsAtUtc,
            durationMinutes: durationMinutes,
            notes: cleanNotes,
            rescheduledFromSessionId: validatedRescheduledFromId,
          );
          return;
        }

        if (validatedRescheduledFromId != null) {
          final replacedSnapshot = await transaction.get(
            _scheduledSessions.doc(validatedRescheduledFromId),
          );
          final replacedData = replacedSnapshot.data();
          if (!replacedSnapshot.exists || replacedData == null) {
            throw StateError('The session being rescheduled no longer exists.');
          }
          final replacedSession = ScheduledSession.fromFirestore(
            replacedSnapshot.id,
            replacedData,
          );
          _verifySessionMatchesRequest(replacedSession, request);
          if (replacedSession.status != ScheduledSessionStatus.accepted ||
              !replacedSession.startsAt.isAfter(DateTime.now().toUtc())) {
            throw StateError(
              'Only an upcoming accepted session can be rescheduled.',
            );
          }
        }

        transaction.set(sessionDocument, {
          'requestId': request.id,
          'participantUids': [request.senderUid, request.receiverUid],
          'proposedByUid': uid,
          'startsAt': Timestamp.fromDate(startsAtUtc),
          'durationMinutes': durationMinutes,
          ...?(cleanNotes == null ? null : {'notes': cleanNotes}),
          ...?(validatedRescheduledFromId == null
              ? null
              : {'rescheduledFromSessionId': validatedRescheduledFromId}),
          'status': ScheduledSessionStatus.pending.name,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } on FirebaseException catch (error, stackTrace) {
      final committedOperation = await _findScheduledSessionOperation(
        validatedOperationId,
        uid,
      );
      if (committedOperation != null) {
        final requestSnapshot = await requestDocument.get();
        final requestData = requestSnapshot.data();
        if (!requestSnapshot.exists || requestData == null) {
          Error.throwWithStackTrace(error, stackTrace);
        }
        final request = _acceptedSwapRequestFromData(
          requestSnapshot.id,
          requestData,
          uid,
        );
        _verifyScheduledSessionOperation(
          committedOperation,
          request: request,
          uid: uid,
          startsAt: startsAtUtc,
          durationMinutes: durationMinutes,
          notes: cleanNotes,
          rescheduledFromSessionId: validatedRescheduledFromId,
        );
        return validatedOperationId;
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
    PushSender.report('session', validatedOperationId);
    return validatedOperationId;
  }

  Future<ScheduledSession?> _findScheduledSessionOperation(
    String operationId,
    String uid,
  ) async {
    final snapshot = await _scheduledSessions
        .where('participantUids', arrayContains: uid)
        .get();
    for (final document in snapshot.docs) {
      if (document.id == operationId) {
        return ScheduledSession.fromFirestore(document.id, document.data());
      }
    }
    return null;
  }

  void _verifyScheduledSessionOperation(
    ScheduledSession session, {
    required SwapRequest request,
    required String uid,
    required DateTime startsAt,
    required int durationMinutes,
    required String? notes,
    required String? rescheduledFromSessionId,
  }) {
    _verifySessionMatchesRequest(session, request);
    if (session.proposedByUid != uid ||
        !session.startsAt.isAtSameMomentAs(startsAt) ||
        session.durationMinutes != durationMinutes ||
        session.notes != notes ||
        session.rescheduledFromSessionId != rescheduledFromSessionId) {
      throw StateError(
        'This operation ID is already associated with a different proposal.',
      );
    }
  }

  Stream<List<ScheduledSession>> watchScheduledSessions() {
    final uid = _requireAuthenticatedUid();
    return _scheduledSessions
        .where('participantUids', arrayContains: uid)
        .snapshots()
        .map((snapshot) {
          final sessions = snapshot.docs
              .map(
                (document) => ScheduledSession.fromFirestore(
                  document.id,
                  document.data(),
                ),
              )
              .toList();
          sessions.sort((first, second) {
            final startOrder = first.startsAt.compareTo(second.startsAt);
            return startOrder != 0
                ? startOrder
                : first.createdAt.compareTo(second.createdAt);
          });
          return List<ScheduledSession>.unmodifiable(sessions);
        });
  }

  Future<void> acceptScheduledSession(String sessionId) async {
    final uid = _requireAuthenticatedUid();
    final validatedSessionId = _validatedDocumentId(sessionId, 'sessionId');
    final sessionDocument = _scheduledSessions.doc(validatedSessionId);

    await _firestore.runTransaction<void>((transaction) async {
      final sessionSnapshot = await transaction.get(sessionDocument);
      final sessionData = sessionSnapshot.data();
      if (!sessionSnapshot.exists || sessionData == null) {
        throw StateError('The session proposal does not exist.');
      }
      final session = ScheduledSession.fromFirestore(
        sessionSnapshot.id,
        sessionData,
      );
      if (!session.participantUids.contains(uid)) {
        throw StateError('Only session participants can respond.');
      }
      if (session.proposedByUid == uid) {
        throw StateError('Only the other participant can accept a proposal.');
      }
      if (session.status != ScheduledSessionStatus.pending) {
        throw StateError('Only pending session proposals can be accepted.');
      }
      if (!session.startsAt.isAfter(DateTime.now().toUtc())) {
        throw StateError(
          'A session proposal cannot be accepted after it starts.',
        );
      }

      final requestSnapshot = await transaction.get(
        _swapRequests.doc(session.requestId),
      );
      final requestData = requestSnapshot.data();
      if (!requestSnapshot.exists || requestData == null) {
        throw StateError('The swap request does not exist.');
      }
      final request = _acceptedSwapRequestFromData(
        requestSnapshot.id,
        requestData,
        uid,
      );
      _verifySessionMatchesRequest(session, request);

      DocumentReference<Map<String, dynamic>>? replacedDocument;
      if (session.rescheduledFromSessionId != null) {
        replacedDocument = _scheduledSessions.doc(
          session.rescheduledFromSessionId,
        );
        final replacedSnapshot = await transaction.get(replacedDocument);
        final replacedData = replacedSnapshot.data();
        if (!replacedSnapshot.exists || replacedData == null) {
          throw StateError(
            'The accepted session being replaced no longer exists.',
          );
        }
        final replacedSession = ScheduledSession.fromFirestore(
          replacedSnapshot.id,
          replacedData,
        );
        _verifySessionMatchesRequest(replacedSession, request);
        if (replacedSession.status != ScheduledSessionStatus.accepted ||
            !replacedSession.startsAt.isAfter(DateTime.now().toUtc())) {
          throw StateError(
            'The original accepted session is no longer available to replace.',
          );
        }
      }

      if (replacedDocument != null) {
        transaction.update(replacedDocument, {
          'status': ScheduledSessionStatus.cancelled.name,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      transaction.update(sessionDocument, {
        'status': ScheduledSessionStatus.accepted.name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    PushSender.report('session', sessionId);
  }

  Future<void> declineScheduledSession(String sessionId) =>
      _updateScheduledSessionStatus(
        sessionId,
        expectedStatus: ScheduledSessionStatus.pending,
        updatedStatus: ScheduledSessionStatus.declined,
      );

  Future<void> cancelScheduledSession(String sessionId) =>
      _updateScheduledSessionStatus(
        sessionId,
        expectedStatus: ScheduledSessionStatus.accepted,
        updatedStatus: ScheduledSessionStatus.cancelled,
      );

  Future<void> _updateScheduledSessionStatus(
    String sessionId, {
    required ScheduledSessionStatus expectedStatus,
    required ScheduledSessionStatus updatedStatus,
  }) async {
    final uid = _requireAuthenticatedUid();
    final validatedSessionId = _validatedDocumentId(sessionId, 'sessionId');
    final sessionDocument = _scheduledSessions.doc(validatedSessionId);

    await _firestore.runTransaction<void>((transaction) async {
      final sessionSnapshot = await transaction.get(sessionDocument);
      final sessionData = sessionSnapshot.data();
      if (!sessionSnapshot.exists || sessionData == null) {
        throw StateError('The scheduled session does not exist.');
      }
      final session = ScheduledSession.fromFirestore(
        sessionSnapshot.id,
        sessionData,
      );
      if (!session.participantUids.contains(uid)) {
        throw StateError('Only session participants can change this session.');
      }
      if (session.status != expectedStatus) {
        throw StateError(
          'Only ${expectedStatus.name} sessions can be ${updatedStatus.name}.',
        );
      }
      if (updatedStatus == ScheduledSessionStatus.cancelled &&
          !session.startsAt.isAfter(DateTime.now().toUtc())) {
        throw StateError('A session cannot be cancelled after it starts.');
      }

      final requestSnapshot = await transaction.get(
        _swapRequests.doc(session.requestId),
      );
      final requestData = requestSnapshot.data();
      if (!requestSnapshot.exists || requestData == null) {
        throw StateError('The swap request does not exist.');
      }
      final request = _acceptedSwapRequestFromData(
        requestSnapshot.id,
        requestData,
        uid,
      );
      _verifySessionMatchesRequest(session, request);

      transaction.update(sessionDocument, {
        'status': updatedStatus.name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    PushSender.report('session', sessionId);
  }

  Future<Conversation> ensureConversationForAcceptedRequest(
    String requestId,
  ) async {
    final uid = _requireAuthenticatedUid();
    final conversationId = _validatedDocumentId(requestId, 'requestId');
    final requestDocument = _swapRequests.doc(conversationId);
    final conversationDocument = _conversations.doc(conversationId);
    List<String>? expectedParticipantUids;
    DocumentReference<Map<String, dynamic>>? pairDocument;

    await _firestore.runTransaction<void>((transaction) async {
      final requestSnapshot = await transaction.get(requestDocument);
      final requestData = requestSnapshot.data();
      if (!requestSnapshot.exists || requestData == null) {
        throw StateError('The swap request does not exist.');
      }

      final swapRequest = SwapRequest.fromFirestore(
        requestSnapshot.id,
        requestData,
      );
      if (swapRequest.status != SwapRequestStatus.accepted) {
        throw StateError('Only accepted swap requests can start a chat.');
      }
      final participantUids = [swapRequest.senderUid, swapRequest.receiverUid];
      expectedParticipantUids = participantUids;
      pairDocument = _requestPair(participantUids[0], participantUids[1]);
      if (!participantUids.contains(uid)) {
        throw StateError('Only swap request participants can start a chat.');
      }

      final conversationSnapshot = await transaction.get(conversationDocument);
      if (conversationSnapshot.exists) {
        final existingData = conversationSnapshot.data();
        if (existingData == null) {
          throw StateError('The existing conversation is invalid.');
        }
        final existing = Conversation.fromFirestore(
          conversationSnapshot.id,
          existingData,
        );
        if (existing.requestId != conversationId ||
            !listEquals(existing.participantUids, participantUids)) {
          throw StateError(
            'The existing conversation does not match its swap request.',
          );
        }
        return;
      }

      transaction.set(conversationDocument, {
        'requestId': conversationId,
        'participantUids': participantUids,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    await _claimPairForOldSwap(pairDocument!, conversationId);

    final snapshot = await conversationDocument.get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null) {
      throw StateError('Firestore did not create the conversation.');
    }
    final conversation = Conversation.fromFirestore(snapshot.id, data);
    if (!listEquals(conversation.participantUids, expectedParticipantUids)) {
      throw StateError(
        'The existing conversation does not match its swap request.',
      );
    }
    return conversation;
  }

  /// Swaps accepted before pair records existed get one when their chat opens.
  Future<void> _claimPairForOldSwap(
    DocumentReference<Map<String, dynamic>> pair,
    String requestId,
  ) async {
    try {
      if ((await pair.get()).exists) return;
      await pair.set({
        'requestId': requestId,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      // Only last seen depends on it here, so the chat still opens.
      debugPrint('Pair record not saved: $error');
    }
  }

  Stream<List<Conversation>> watchConversations() {
    final uid = _requireAuthenticatedUid();
    return _conversations
        .where('participantUids', arrayContains: uid)
        .snapshots()
        .map((snapshot) {
          final conversations = snapshot.docs
              .map(
                (document) =>
                    Conversation.fromFirestore(document.id, document.data()),
              )
              .toList();
          conversations.sort(
            (first, second) => second.updatedAt.compareTo(first.updatedAt),
          );
          return List<Conversation>.unmodifiable(conversations);
        });
  }

  static const messagePageSize = 30;

  Query<Map<String, dynamic>> _newestMessages(String requestId) {
    final id = _validatedDocumentId(requestId, 'requestId');
    return _conversations
        .doc(id)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(messagePageSize);
  }

  /// Oldest first, as the chat shows them.
  List<ConversationMessage> _messagesFrom(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) => List.unmodifiable([
    for (final document in snapshot.docs.reversed)
      ConversationMessage.fromFirestore(document.id, document.data()),
  ]);

  /// The newest messages, live. Earlier ones come from [getOlderMessages].
  Stream<List<ConversationMessage>> watchMessages(String requestId) {
    _requireAuthenticatedUid();
    return _newestMessages(requestId).snapshots().map(_messagesFrom);
  }

  Future<List<ConversationMessage>> getOlderMessages(
    String requestId,
    DateTime before,
  ) async {
    _requireAuthenticatedUid();
    return _messagesFrom(
      await _newestMessages(
        requestId,
      ).startAfter([Timestamp.fromDate(before)]).get(),
    );
  }

  /// For chats whose conversation does not hold its last message yet.
  Future<ConversationMessage?> getLastMessage(String requestId) async {
    _requireAuthenticatedUid();
    return _messagesFrom(
      await _newestMessages(requestId).limit(1).get(),
    ).firstOrNull;
  }

  Stream<Conversation?> watchConversation(String requestId) {
    _requireAuthenticatedUid();
    return _conversations
        .doc(_validatedDocumentId(requestId, 'requestId'))
        .snapshots()
        .map((snapshot) {
          final data = snapshot.data();
          return data == null
              ? null
              : Conversation.fromFirestore(snapshot.id, data);
        });
  }

  /// Clears this student's unread count and turns the sender's ticks to read.
  Future<void> markConversationRead(String requestId) async {
    final uid = _requireAuthenticatedUid();
    await _conversations
        .doc(_validatedDocumentId(requestId, 'requestId'))
        .update({
          FieldPath(['unread', uid]): 0,
          FieldPath(['readAt', uid]): FieldValue.serverTimestamp(),
        });
  }

  String generateMessageId({required String requestId}) {
    _requireAuthenticatedUid();
    final conversationId = _validatedDocumentId(requestId, 'requestId');
    return _conversations.doc(conversationId).collection('messages').doc().id;
  }

  Future<String> sendMessage({
    required String requestId,
    required String messageId,
    required String text,
    MessageReply? replyTo,
  }) => _writeMessage(
    requestId: requestId,
    messageId: messageId,
    text: text,
    replyTo: replyTo,
  );

  Future<String> sendAttachment({
    required String requestId,
    required String messageId,
    required ChatAttachment attachment,
  }) => _writeMessage(
    requestId: requestId,
    messageId: messageId,
    text: '',
    attachment: attachment,
  );

  /// Fits the 200-character limit of previews and quoted messages.
  static String shortPreview(String text) => text.length <= 200
      ? text
      // Whole characters only, and emoji can count double.
      : '${String.fromCharCodes(text.runes.take(90))}...';

  Future<String> _writeMessage({
    required String requestId,
    required String messageId,
    required String text,
    ChatAttachment? attachment,
    MessageReply? replyTo,
  }) async {
    final uid = _requireAuthenticatedUid();
    final conversationId = _validatedDocumentId(requestId, 'requestId');
    final validatedMessageId = _validatedDocumentId(messageId, 'messageId');
    final cleanText = text.trim();
    if ((cleanText.isEmpty && attachment == null) ||
        cleanText.length > ConversationMessage.maxTextLength) {
      throw ArgumentError.value(
        text,
        'text',
        'Must contain 1-${ConversationMessage.maxTextLength} characters.',
      );
    }

    final conversation = _conversations.doc(conversationId);
    final message = conversation.collection('messages').doc(validatedMessageId);
    await _firestore.runTransaction<void>((transaction) async {
      final existing = await transaction.get(message);
      if (existing.exists) {
        final data = existing.data();
        if (data == null ||
            (data['attachment'] as Map?)?['path'] != attachment?.path ||
            data['senderUid'] != uid ||
            data['text'] != cleanText ||
            data['createdAt'] is! Timestamp) {
          throw StateError(
            'This message ID is already associated with different content.',
          );
        }
        return;
      }

      final conversationData = (await transaction.get(conversation)).data();
      if (conversationData == null) {
        throw StateError('This conversation does not exist.');
      }
      final receiver = Conversation.fromFirestore(
        conversationId,
        conversationData,
      ).otherUid(uid);
      transaction.set(message, {
        'senderUid': uid,
        'text': cleanText,
        if (attachment != null) 'attachment': attachment.toMap(),
        if (replyTo != null)
          'replyTo': {
            'id': replyTo.id,
            'senderUid': replyTo.senderUid,
            'text': shortPreview(replyTo.text),
          },
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (receiver == null) return;
      transaction.update(conversation, {
        'lastMessage': {
          'id': validatedMessageId,
          'senderUid': uid,
          'text': shortPreview(
            cleanText.isEmpty ? attachment!.label : cleanText,
          ),
        },
        FieldPath(['unread', receiver]): FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    PushSender.report('message', conversationId);
    return message.id;
  }

  Student _studentFromFirestore(String uid, Map<String, dynamic> data) =>
      Student.fromFirestore(
        uid,
        data,
        storageBucket: _firestore.app.options.storageBucket,
        storageProjectId: _firestore.app.options.projectId,
      );

  Stream<List<Student>> watchPublicProfiles() {
    _requireAuthenticatedUid();
    return _publicProfiles.snapshots().map(
      (snapshot) => snapshot.docs
          .map(
            (document) => _studentFromFirestore(document.id, document.data()),
          )
          .toList(growable: false),
    );
  }

  /// Names and photos change rarely, so every screen shares what was read in
  /// the last few minutes.
  static const _profileLifetime = Duration(minutes: 5);
  static final Map<String, (DateTime, Student)> _recentProfiles = {};
  static DateTime? _allLoadedAt;

  static void clearProfileCache() {
    _recentProfiles.clear();
    _allLoadedAt = null;
  }

  static bool _isRecent(DateTime? time) =>
      time != null && DateTime.now().difference(time) < _profileLifetime;

  List<Student> _rememberProfiles(QuerySnapshot<Map<String, dynamic>> result) {
    final now = DateTime.now();
    final students = [
      for (final document in result.docs)
        _studentFromFirestore(document.id, document.data()),
    ];
    for (final student in students) {
      _recentProfiles[student.id!] = (now, student);
    }
    return students;
  }

  static const studentPageSize = 20;

  /// One page of students by name. Pass the last one to get the next page.
  Future<List<Student>> getStudentPage({Student? after}) async {
    _requireAuthenticatedUid();
    var query = _publicProfiles
        .orderBy('displayName')
        .orderBy(FieldPath.documentId)
        .limit(studentPageSize);
    if (after != null) query = query.startAfter([after.name, after.id]);
    return _rememberProfiles(await query.get());
  }

  /// Everyone, for search and matching: Firestore cannot search inside text.
  Future<List<Student>> getAllStudents({bool refresh = false}) async {
    _requireAuthenticatedUid();
    if (refresh || !_isRecent(_allLoadedAt)) {
      final students = _rememberProfiles(await _publicProfiles.get());
      final ids = {for (final student in students) student.id};
      _recentProfiles.removeWhere((id, _) => !ids.contains(id));
      _allLoadedAt = DateTime.now();
    }
    return [for (final (_, student) in _recentProfiles.values) student];
  }

  /// The copy on this device, or null. Never waits for the network.
  Future<Student?> getSavedProfile(String uid) async {
    try {
      final snapshot = await _publicProfiles
          .doc(uid)
          .get(const GetOptions(source: Source.cache));
      final data = snapshot.data();
      return data == null ? null : _studentFromFirestore(uid, data);
    } on FirebaseException {
      return null;
    }
  }

  Future<Student?> getPublicProfile(String uid) async {
    final me = _requireAuthenticatedUid();
    if (uid.trim().isEmpty) {
      throw ArgumentError.value(uid, 'uid', 'Must not be empty.');
    }
    if (_recentProfiles[uid] case (
      final time,
      final student,
    ) when uid != me && _isRecent(time)) {
      return student;
    }

    final snapshot = await _publicProfiles.doc(uid).get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final student = _studentFromFirestore(snapshot.id, data);
    _recentProfiles[uid] = (DateTime.now(), student);
    return student;
  }

  DocumentReference<Map<String, dynamic>> _presence(String uid) =>
      _firestore.collection('presence').doc(uid);

  Future<void> setPresence({required bool online}) => _presence(
    _requireAuthenticatedUid(),
  ).set({'online': online, 'lastSeen': FieldValue.serverTimestamp()});

  /// Visible only between connected students.
  Stream<PresenceValue?> watchPresence(String uid) =>
      _presence(uid).snapshots().map((snapshot) {
        final data = snapshot.data();
        final lastSeen = data?['lastSeen'];
        return lastSeen is Timestamp
            ? (online: data!['online'] == true, lastSeen: lastSeen.toDate())
            : null;
      });

  /// What this student has seen, cleared and deleted, on any device.
  Stream<AccountState> watchAccountState() => _users
      .doc(_requireAuthenticatedUid())
      .snapshots()
      .map(
        (snapshot) => AccountState.fromFirestore(snapshot.data() ?? const {}),
      );

  Future<void> markNotificationsSeen() =>
      _users.doc(_requireAuthenticatedUid()).set({
        'notificationsSeenAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  /// Removes one notification from this student's list.
  Future<void> dismissNotification(String id) =>
      _users.doc(_requireAuthenticatedUid()).set({
        'dismissedNotifications': FieldValue.arrayUnion([id]),
      }, SetOptions(merge: true));

  /// Undo for [dismissNotification].
  Future<void> restoreNotification(String id) =>
      _users.doc(_requireAuthenticatedUid()).set({
        'dismissedNotifications': FieldValue.arrayRemove([id]),
      }, SetOptions(merge: true));

  /// Removes every notification up to now. Later ones still appear.
  Future<void> clearNotifications() =>
      _users.doc(_requireAuthenticatedUid()).set({
        'notificationsClearedAt': FieldValue.serverTimestamp(),
        // The time already covers these, so the list can start again.
        'dismissedNotifications': <String>[],
      }, SetOptions(merge: true));

  /// Deletes a chat for this student only: its messages up to now are hidden
  /// on all their devices. The other student keeps the chat, and a new message
  /// brings it back without the old ones.
  Future<void> deleteChatForMe(String requestId) =>
      _users.doc(_requireAuthenticatedUid()).set({
        'clearedChats': {
          _validatedDocumentId(requestId, 'requestId'):
              FieldValue.serverTimestamp(),
        },
      }, SetOptions(merge: true));

  Future<Student> createUserProfile(
    String uid,
    Student profile, {
    String? email,
  }) async {
    if (uid.isEmpty || profile.id != uid || _requireAuthenticatedUid() != uid) {
      throw ArgumentError(
        'The profile ID must match the authenticated user ID.',
      );
    }

    final document = _publicProfiles.doc(uid);
    await _firestore.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(document);
      if (snapshot.exists) return;
      transaction.set(document, {
        ...profile.toFirestore(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    await ensurePrivateUser(uid, email: email);
    final storedProfile = await getUserProfile(uid);
    if (storedProfile == null) {
      throw StateError('Firestore did not create the profile for user $uid.');
    }
    return storedProfile;
  }

  Future<Student?> getUserProfile(String uid) async {
    return getPublicProfile(uid);
  }

  Future<void> ensurePrivateUser(String uid, {String? email}) async {
    if (uid.isEmpty || _requireAuthenticatedUid() != uid) {
      throw ArgumentError.value(uid, 'uid', 'Must not be empty.');
    }

    final document = _users.doc(uid);
    await _firestore.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(document);
      transaction.set(document, {
        if (email != null && email.isNotEmpty) 'email': email,
        if (!snapshot.exists) 'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }

  Future<void> updateUserProfile(String uid, Student profile) async {
    if (uid.isEmpty || profile.id != uid || _requireAuthenticatedUid() != uid) {
      throw ArgumentError(
        'The profile ID must match the authenticated user ID.',
      );
    }
    await _publicProfiles.doc(uid).update({
      ...profile.toFirestore(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<String> submitSessionRating({
    required String sessionId,
    required int rating,
    String? comment,
  }) async {
    final uid = _requireAuthenticatedUid();
    final validatedSessionId = _validatedDocumentId(sessionId, 'sessionId');
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(validatedSessionId)) {
      throw ArgumentError.value(
        sessionId,
        'sessionId',
        'Must be a valid scheduled session ID.',
      );
    }
    if (rating < SessionRating.minRating || rating > SessionRating.maxRating) {
      throw ArgumentError.value(
        rating,
        'rating',
        'Rating must be between ${SessionRating.minRating} and '
            '${SessionRating.maxRating}.',
      );
    }
    final cleanComment = comment?.trim();
    if (cleanComment != null &&
        cleanComment.length > SessionRating.maxCommentLength) {
      throw ArgumentError.value(
        comment,
        'comment',
        'Feedback must be ${SessionRating.maxCommentLength} characters or fewer.',
      );
    }

    final sessionDocument = _scheduledSessions.doc(validatedSessionId);
    final ratingId = SessionRating.documentId(validatedSessionId, uid);
    final ratingDocument = _sessionRatings.doc(ratingId);

    await _firestore.runTransaction<void>((transaction) async {
      final sessionSnapshot = await transaction.get(sessionDocument);
      final sessionData = sessionSnapshot.data();
      if (!sessionSnapshot.exists || sessionData == null) {
        throw StateError('The scheduled session does not exist.');
      }
      final session = ScheduledSession.fromFirestore(
        sessionSnapshot.id,
        sessionData,
      );
      if (!session.participantUids.contains(uid)) {
        throw StateError('Only session participants can rate this session.');
      }
      if (session.status != ScheduledSessionStatus.accepted) {
        throw StateError('Only accepted sessions can be rated.');
      }
      if (!session.isCompletedAt(DateTime.now().toUtc())) {
        throw StateError(
          'You can rate this session after its scheduled end time.',
        );
      }

      final existingRating = await transaction.get(ratingDocument);
      if (existingRating.exists) {
        throw StateError('You have already rated this session.');
      }

      final revieweeUid = session.participantUids.firstWhere(
        (participant) => participant != uid,
      );

      transaction.set(ratingDocument, {
        'sessionId': session.id,
        'requestId': session.requestId,
        'reviewerUid': uid,
        'revieweeUid': revieweeUid,
        'rating': rating,
        if (cleanComment != null && cleanComment.isNotEmpty)
          'comment': cleanComment,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    return ratingId;
  }

  /// Submits one immutable 1–5 star rating for an accepted swap request.
  Future<String> submitSwapRating({
    required String requestId,
    required int rating,
    String? comment,
  }) async {
    final uid = _requireAuthenticatedUid();
    final validatedRequestId = _validatedDocumentId(requestId, 'requestId');
    final sessionId = SessionRating.swapSessionId(validatedRequestId);
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(sessionId)) {
      throw ArgumentError.value(
        requestId,
        'requestId',
        'Must be a valid swap request ID.',
      );
    }
    if (rating < SessionRating.minRating || rating > SessionRating.maxRating) {
      throw ArgumentError.value(
        rating,
        'rating',
        'Rating must be between ${SessionRating.minRating} and '
            '${SessionRating.maxRating}.',
      );
    }
    final cleanComment = comment?.trim();
    if (cleanComment != null &&
        cleanComment.length > SessionRating.maxCommentLength) {
      throw ArgumentError.value(
        comment,
        'comment',
        'Feedback must be ${SessionRating.maxCommentLength} characters or fewer.',
      );
    }

    final requestDocument = _swapRequests.doc(validatedRequestId);
    final ratingId = SessionRating.swapDocumentId(validatedRequestId, uid);
    final ratingDocument = _sessionRatings.doc(ratingId);

    await _firestore.runTransaction<void>((transaction) async {
      final requestSnapshot = await transaction.get(requestDocument);
      final requestData = requestSnapshot.data();
      if (!requestSnapshot.exists || requestData == null) {
        throw StateError('This swap request does not exist.');
      }
      final request = SwapRequest.fromFirestore(
        requestSnapshot.id,
        requestData,
      );
      if (request.senderUid != uid && request.receiverUid != uid) {
        throw StateError('Only swap participants can rate this swap.');
      }
      if (request.status != SwapRequestStatus.accepted) {
        throw StateError('Only accepted swaps can be rated.');
      }

      final existingRating = await transaction.get(ratingDocument);
      if (existingRating.exists) {
        throw StateError('You have already rated this swap.');
      }

      final revieweeUid = request.senderUid == uid
          ? request.receiverUid
          : request.senderUid;

      transaction.set(ratingDocument, {
        'sessionId': sessionId,
        'requestId': request.id,
        'reviewerUid': uid,
        'revieweeUid': revieweeUid,
        'rating': rating,
        if (cleanComment != null && cleanComment.isNotEmpty)
          'comment': cleanComment,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    return ratingId;
  }

  Future<SessionRating?> getSwapRating({
    required String requestId,
    String? reviewerUid,
  }) => getSessionRating(
    sessionId: SessionRating.swapSessionId(
      _validatedDocumentId(requestId, 'requestId'),
    ),
    reviewerUid: reviewerUid,
  );

  Future<SessionRating?> getSessionRating({
    required String sessionId,
    String? reviewerUid,
  }) async {
    final currentUid = _requireAuthenticatedUid();
    final validatedSessionId = _validatedDocumentId(sessionId, 'sessionId');
    final targetReviewer = reviewerUid ?? currentUid;
    final ratingId = SessionRating.documentId(
      validatedSessionId,
      targetReviewer,
    );
    final snapshot = await _sessionRatings.doc(ratingId).get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    return SessionRating.fromFirestore(snapshot.id, data);
  }

  Stream<List<SessionRating>> _watchSessionRatings(
    Query<Map<String, dynamic>> query,
  ) => query.snapshots().map((snapshot) {
    final ratings = snapshot.docs
        .map((doc) => SessionRating.fromFirestore(doc.id, doc.data()))
        .toList();
    ratings.sort(
      (first, second) => second.createdAt.compareTo(first.createdAt),
    );
    return List<SessionRating>.unmodifiable(ratings);
  });

  Stream<List<SessionRating>> watchRatingsForStudent(String uid) {
    _requireAuthenticatedUid();
    final cleanUid = _validatedDocumentId(uid, 'uid');
    return _watchSessionRatings(
      _sessionRatings.where('revieweeUid', isEqualTo: cleanUid),
    );
  }

  Stream<List<SessionRating>> watchMySubmittedRatings() {
    final uid = _requireAuthenticatedUid();
    return _watchSessionRatings(
      _sessionRatings.where('reviewerUid', isEqualTo: uid),
    );
  }

  Future<bool> isCurrentUserAdmin() async {
    final user = _auth.currentUser;
    if (user == null || !user.emailVerified) return false;
    try {
      final tokenResult = await user.getIdTokenResult();
      if (tokenResult.claims?['admin'] == true) return true;
    } catch (_) {
      // Fall back to server-only admins/{uid} document check.
    }
    try {
      final doc = await _admins.doc(user.uid).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  Future<UserSuspension?> getCurrentUserSuspension() async {
    final user = _auth.currentUser;
    if (user == null || !user.emailVerified) return null;
    try {
      final doc = await _suspendedUsers.doc(user.uid).get();
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      return UserSuspension.fromFirestore(doc.id, data);
    } catch (_) {
      return null;
    }
  }

  Future<String> submitSecurityReport({
    required String targetUid,
    required SecurityReportCategory category,
    required String reason,
  }) async {
    final uid = _requireAuthenticatedUid();
    final cleanTargetUid = _validatedDocumentId(targetUid, 'targetUid');
    if (cleanTargetUid == uid) {
      throw ArgumentError.value(
        targetUid,
        'targetUid',
        'You cannot report yourself.',
      );
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty ||
        cleanReason.length > SecurityReport.maxReasonLength) {
      throw ArgumentError.value(
        reason,
        'reason',
        'Please provide a reason between 1 and '
            '${SecurityReport.maxReasonLength} characters.',
      );
    }

    final reportDoc = _reports.doc();
    await reportDoc.set({
      'reporterUid': uid,
      'targetUid': cleanTargetUid,
      'category': category.wireValue,
      'reason': cleanReason,
      'status': SecurityReportStatus.open.name,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return reportDoc.id;
  }

  Stream<List<SecurityReport>> watchAllReports() {
    _requireAuthenticatedUid();
    return _reports.snapshots().map((snapshot) {
      final reports = snapshot.docs
          .map((doc) => SecurityReport.fromFirestore(doc.id, doc.data()))
          .toList();
      reports.sort(
        (first, second) => second.createdAt.compareTo(first.createdAt),
      );
      return List<SecurityReport>.unmodifiable(reports);
    });
  }

  Stream<List<UserSuspension>> watchAllSuspensions() {
    _requireAuthenticatedUid();
    return _suspendedUsers.snapshots().map((snapshot) {
      final suspensions = snapshot.docs
          .map((doc) => UserSuspension.fromFirestore(doc.id, doc.data()))
          .toList();
      suspensions.sort(
        (first, second) => second.createdAt.compareTo(first.createdAt),
      );
      return List<UserSuspension>.unmodifiable(suspensions);
    });
  }

  Stream<List<AdminAuditLog>> watchAuditLogs() {
    _requireAuthenticatedUid();
    return _auditLogs.snapshots().map((snapshot) {
      final logs = snapshot.docs
          .map((doc) => AdminAuditLog.fromFirestore(doc.id, doc.data()))
          .toList();
      logs.sort((first, second) => second.createdAt.compareTo(first.createdAt));
      return List<AdminAuditLog>.unmodifiable(logs);
    });
  }

  Stream<List<SessionRating>> watchAllSessionRatings() {
    _requireAuthenticatedUid();
    return _watchSessionRatings(_sessionRatings);
  }

  Stream<List<SwapRequest>> watchAllSwapRequestsForAdmin() {
    _requireAuthenticatedUid();
    return _watchRequests(_swapRequests);
  }

  Stream<List<ScheduledSession>> watchAllScheduledSessionsForAdmin() {
    _requireAuthenticatedUid();
    return _scheduledSessions.snapshots().map((snapshot) {
      final sessions = snapshot.docs
          .map((doc) => ScheduledSession.fromFirestore(doc.id, doc.data()))
          .toList();
      sessions.sort(
        (first, second) => second.startsAt.compareTo(first.startsAt),
      );
      return List<ScheduledSession>.unmodifiable(sessions);
    });
  }

  Future<void> suspendUser({
    required String targetUid,
    required String reason,
  }) async {
    final actorUid = _requireAuthenticatedUid();
    final cleanTargetUid = _validatedDocumentId(targetUid, 'targetUid');
    if (cleanTargetUid == actorUid) {
      throw ArgumentError('Admins cannot suspend their own account.');
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty ||
        cleanReason.length > UserSuspension.maxReasonLength) {
      throw ArgumentError(
        'Suspension reason must be 1–${UserSuspension.maxReasonLength} characters.',
      );
    }

    final batch = _firestore.batch();
    batch.set(_suspendedUsers.doc(cleanTargetUid), {
      'reason': cleanReason,
      'suspendedByUid': actorUid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.set(_auditLogs.doc(), {
      'actorUid': actorUid,
      'action': 'suspend_user',
      'targetId': cleanTargetUid,
      'details': cleanReason,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  Future<void> unsuspendUser({
    required String targetUid,
    String note = 'Account reinstated by administrator.',
  }) async {
    final actorUid = _requireAuthenticatedUid();
    final cleanTargetUid = _validatedDocumentId(targetUid, 'targetUid');
    final cleanNote = note.trim().isEmpty
        ? 'Account reinstated by administrator.'
        : note.trim();

    final batch = _firestore.batch();
    batch.delete(_suspendedUsers.doc(cleanTargetUid));
    batch.set(_auditLogs.doc(), {
      'actorUid': actorUid,
      'action': 'unsuspend_user',
      'targetId': cleanTargetUid,
      'details': cleanNote.length > AdminAuditLog.maxDetailsLength
          ? cleanNote.substring(0, AdminAuditLog.maxDetailsLength)
          : cleanNote,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  Future<void> updateReportStatus({
    required String reportId,
    required SecurityReportStatus status,
    String? resolutionNote,
  }) async {
    final actorUid = _requireAuthenticatedUid();
    final cleanReportId = _validatedDocumentId(reportId, 'reportId');
    final cleanNote = resolutionNote?.trim();
    if (cleanNote != null &&
        cleanNote.length > SecurityReport.maxResolutionNoteLength) {
      throw ArgumentError(
        'Resolution note must be ${SecurityReport.maxResolutionNoteLength} characters or fewer.',
      );
    }

    final batch = _firestore.batch();
    batch.update(_reports.doc(cleanReportId), {
      'status': status.name,
      if (cleanNote != null && cleanNote.isNotEmpty)
        'resolutionNote': cleanNote,
      'reviewedByUid': actorUid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(_auditLogs.doc(), {
      'actorUid': actorUid,
      'action': 'report_${status.name}',
      'targetId': cleanReportId,
      'details': (cleanNote != null && cleanNote.isNotEmpty)
          ? cleanNote
          : 'Marked report as ${status.name}.',
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  Future<void> removeSessionRatingAsAdmin({
    required String ratingId,
    required String reason,
  }) async {
    final actorUid = _requireAuthenticatedUid();
    final cleanRatingId = _validatedDocumentId(ratingId, 'ratingId');
    final cleanReason = reason.trim().isEmpty
        ? 'Removed violating review.'
        : reason.trim();

    final batch = _firestore.batch();
    batch.delete(_sessionRatings.doc(cleanRatingId));
    batch.set(_auditLogs.doc(), {
      'actorUid': actorUid,
      'action': 'remove_rating',
      'targetId': cleanRatingId,
      'details': cleanReason.length > AdminAuditLog.maxDetailsLength
          ? cleanReason.substring(0, AdminAuditLog.maxDetailsLength)
          : cleanReason,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  Future<void> removePublicProfileAsAdmin({
    required String targetUid,
    required String reason,
  }) async {
    final actorUid = _requireAuthenticatedUid();
    final cleanTargetUid = _validatedDocumentId(targetUid, 'targetUid');
    if (cleanTargetUid == actorUid) {
      throw ArgumentError('Admins cannot delete their own profile here.');
    }
    final cleanReason = reason.trim().isEmpty
        ? 'Removed violating public profile.'
        : reason.trim();

    final batch = _firestore.batch();
    batch.delete(_publicProfiles.doc(cleanTargetUid));
    batch.set(_auditLogs.doc(), {
      'actorUid': actorUid,
      'action': 'remove_profile',
      'targetId': cleanTargetUid,
      'details': cleanReason.length > AdminAuditLog.maxDetailsLength
          ? cleanReason.substring(0, AdminAuditLog.maxDetailsLength)
          : cleanReason,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }
}
