import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;

import '../models/conversation.dart';
import '../models/message.dart';
import '../models/scheduled_session.dart';
import '../models/student.dart';
import '../models/swap_request.dart';
import '../utils/skill_names.dart';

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

  Stream<List<SwapRequest>> watchIncomingRequests() {
    final uid = _requireAuthenticatedUid();
    return _watchRequests(_swapRequests.where('receiverUid', isEqualTo: uid));
  }

  Stream<List<SwapRequest>> watchOutgoingRequests() {
    final uid = _requireAuthenticatedUid();
    return _watchRequests(_swapRequests.where('senderUid', isEqualTo: uid));
  }

  /// The duplicate lookup is best-effort; concurrent clients can still race.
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

    final outgoingRequests = await _swapRequests
        .where('senderUid', isEqualTo: senderUid)
        .get();
    final duplicate = outgoingRequests.docs.any((document) {
      final data = document.data();
      return data['receiverUid'] == cleanReceiverUid &&
          (cleanStoredSkillKey(data['offeredSkillKey']) ??
                  cleanStoredSkillKey(data['offeredSkill'])) ==
              offeredSkillKey &&
          (cleanStoredSkillKey(data['requestedSkillKey']) ??
                  cleanStoredSkillKey(data['requestedSkill'])) ==
              requestedSkillKey &&
          data['status'] == SwapRequestStatus.pending.name;
    });
    if (duplicate) {
      throw StateError('A matching pending swap request already exists.');
    }

    final senderProfile = _publicProfiles.doc(senderUid);
    final receiverProfile = _publicProfiles.doc(cleanReceiverUid);
    final requestDocument = _swapRequests.doc();

    await _firestore.runTransaction<void>((transaction) async {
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
    });
    return requestDocument.id;
  }

  Future<void> acceptSwapRequest(String requestId) =>
      _updateSwapRequestStatus(requestId, SwapRequestStatus.accepted);

  Future<void> rejectSwapRequest(String requestId) =>
      _updateSwapRequestStatus(requestId, SwapRequestStatus.rejected);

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
  }

  Future<Conversation> ensureConversationForAcceptedRequest(
    String requestId,
  ) async {
    final uid = _requireAuthenticatedUid();
    final conversationId = _validatedDocumentId(requestId, 'requestId');
    final requestDocument = _swapRequests.doc(conversationId);
    final conversationDocument = _conversations.doc(conversationId);
    List<String>? expectedParticipantUids;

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

  Stream<List<ConversationMessage>> watchMessages(String requestId) {
    _requireAuthenticatedUid();
    final conversationId = _validatedDocumentId(requestId, 'requestId');
    return _conversations
        .doc(conversationId)
        .collection('messages')
        .orderBy('createdAt')
        .snapshots()
        .map(
          (snapshot) => List<ConversationMessage>.unmodifiable(
            snapshot.docs
                .map(
                  (document) => ConversationMessage.fromFirestore(
                    document.id,
                    document.data(),
                  ),
                )
                .toList(),
          ),
        );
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
  }) async {
    final uid = _requireAuthenticatedUid();
    final conversationId = _validatedDocumentId(requestId, 'requestId');
    final validatedMessageId = _validatedDocumentId(messageId, 'messageId');
    final cleanText = text.trim();
    if (cleanText.isEmpty ||
        cleanText.length > ConversationMessage.maxTextLength) {
      throw ArgumentError.value(
        text,
        'text',
        'Must contain 1-${ConversationMessage.maxTextLength} characters.',
      );
    }

    final message = _conversations
        .doc(conversationId)
        .collection('messages')
        .doc(validatedMessageId);
    await _firestore.runTransaction<void>((transaction) async {
      final existing = await transaction.get(message);
      if (existing.exists) {
        final data = existing.data();
        if (data == null ||
            data.length != 3 ||
            data['senderUid'] != uid ||
            data['text'] != cleanText ||
            data['createdAt'] is! Timestamp) {
          throw StateError(
            'This message ID is already associated with different content.',
          );
        }
        return;
      }

      transaction.set(message, {
        'senderUid': uid,
        'text': cleanText,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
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

  Future<Student?> getPublicProfile(String uid) async {
    _requireAuthenticatedUid();
    if (uid.trim().isEmpty) {
      throw ArgumentError.value(uid, 'uid', 'Must not be empty.');
    }

    final snapshot = await _publicProfiles.doc(uid).get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    return _studentFromFirestore(snapshot.id, data);
  }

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
}
