import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/message.dart';
import 'push_sender.dart';

enum CallStatus {
  ringing,
  active,
  ended,
  declined,
  missed;

  bool get isOver => this == ended || this == declined || this == missed;
}

/// One voice or video call between the two students of a conversation.
class Call {
  const Call({
    required this.id,
    required this.requestId,
    required this.callerUid,
    required this.calleeUid,
    required this.video,
    required this.status,
    required this.offer,
    required this.answer,
    required this.createdAt,
    this.reached = false,
  });

  factory Call.fromFirestore(String id, Map<String, dynamic> data) => Call(
    id: id,
    requestId: data['requestId'] as String,
    callerUid: data['callerUid'] as String,
    calleeUid: data['calleeUid'] as String,
    video: data['video'] as bool,
    status: CallStatus.values.byName(data['status'] as String),
    offer: data['offer'] as String,
    answer: data['answer'] as String,
    // Null only in the local snapshot, before the server sets the time.
    createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    reached: data['reached'] == true,
  );

  /// After this long without an answer, a call counts as missed.
  static const ringTime = Duration(seconds: 30);

  final String id;
  final String requestId;
  final String callerUid;
  final String calleeUid;
  final bool video;
  final CallStatus status;
  final String offer;
  final String answer;
  final DateTime createdAt;

  /// Set by the receiving phone once the call has arrived there.
  final bool reached;

  /// False for a call left ringing because the caller's app closed.
  bool get isFresh =>
      DateTime.now().difference(createdAt) <
      ringTime + const Duration(seconds: 15);
}

typedef CallCandidate = ({String candidate, String? mid, int? lineIndex});

/// Call set-up through Firestore. Audio and video never pass through it: they
/// go directly (and encrypted) between the two devices.
class CallService {
  CallService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  String get _uid {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('Sign in to make a call.');
    return uid;
  }

  CollectionReference<Map<String, dynamic>> get _calls =>
      _firestore.collection('calls');

  CollectionReference<Map<String, dynamic>> _candidates(String callId) =>
      _calls.doc(callId).collection('candidates');

  Future<String> createCall({
    required String requestId,
    required String calleeUid,
    required bool video,
    required String offer,
  }) async {
    final document = _calls.doc();
    await document.set({
      'requestId': requestId,
      'callerUid': _uid,
      'calleeUid': calleeUid,
      'video': video,
      'status': CallStatus.ringing.name,
      'offer': offer,
      'answer': '',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    PushSender.report('call', document.id);
    return document.id;
  }

  Future<void> answerCall(String callId, String answer) =>
      _calls.doc(callId).update({
        'status': CallStatus.active.name,
        'answer': answer,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// Finishes the call, erases the connection details, which contain network
  /// addresses, and leaves an entry in the chat.
  Future<void> finishCall(
    String callId,
    CallStatus status, {
    Duration length = Duration.zero,
  }) async {
    final document = _calls.doc(callId);
    final finished = {
      'status': status.name,
      'offer': '',
      'answer': '',
      'updatedAt': FieldValue.serverTimestamp(),
    };
    try {
      await _firestore.runTransaction<void>((transaction) async {
        final data = (await transaction.get(document)).data();
        if (data == null) return;
        final call = Call.fromFirestore(callId, data);
        // The other phone was faster.
        if (call.status.isOver) return;
        final conversation = _firestore
            .collection('conversations')
            .doc(call.requestId);
        final messageId = 'call_$callId';
        transaction
          ..update(document, finished)
          ..set(conversation.collection('messages').doc(messageId), {
            'senderUid': call.callerUid,
            'text': '',
            'call': {
              'id': callId,
              'video': call.video,
              'status': status.name,
              'seconds': length.inSeconds,
            },
            'createdAt': FieldValue.serverTimestamp(),
          })
          ..update(conversation, {
            'lastMessage': {
              'id': messageId,
              'senderUid': call.callerUid,
              'text': CallEntry.labelFor(
                video: call.video,
                status: status.name,
              ),
            },
            // Only a missed call is news to the person who was called.
            FieldPath(['unread', call.calleeUid]): FieldValue.increment(
              status == CallStatus.missed ? 1 : 0,
            ),
            'updatedAt': FieldValue.serverTimestamp(),
          });
      });
      if (status == CallStatus.missed) PushSender.report('missed_call', callId);
    } on FirebaseException catch (error) {
      // For example after a block. Ending the call matters more than the entry.
      debugPrint('Call entry not saved: $error');
      await document.update(finished);
    }
  }

  /// Tells the caller this phone got the call, so they see "Ringing".
  Future<void> markReached(String callId) async {
    try {
      await _calls.doc(callId).update({
        'reached': true,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      // Only changes a label on the caller's screen.
      debugPrint('Call not marked as reached: $error');
    }
  }

  /// From the phone's own call screen. Does nothing once the call is answered.
  Future<void> declineIfRinging(String callId) async {
    final call = await getCall(callId);
    if (call?.status == CallStatus.ringing) {
      await finishCall(callId, CallStatus.declined);
    }
  }

  Future<Call?> getCall(String callId) async {
    final data = (await _calls.doc(callId).get()).data();
    return data == null ? null : Call.fromFirestore(callId, data);
  }

  Stream<List<Call>> watchMissedCalls() => _calls
      .where('calleeUid', isEqualTo: _uid)
      .where('status', isEqualTo: CallStatus.missed.name)
      .orderBy('createdAt', descending: true)
      .limit(20)
      .snapshots()
      .map(
        (snapshot) => [
          for (final document in snapshot.docs)
            Call.fromFirestore(document.id, document.data()),
        ],
      );

  Stream<Call?> watchCall(String callId) =>
      _calls.doc(callId).snapshots().map((snapshot) {
        final data = snapshot.data();
        return data == null ? null : Call.fromFirestore(snapshot.id, data);
      });

  Stream<List<Call>> watchIncomingCalls() => _calls
      .where('calleeUid', isEqualTo: _uid)
      .where('status', isEqualTo: CallStatus.ringing.name)
      .snapshots()
      .map(
        (snapshot) => snapshot.docs
            .map((document) => Call.fromFirestore(document.id, document.data()))
            .where((call) => call.isFresh)
            .toList(growable: false),
      );

  Future<void> addCandidate(String callId, CallCandidate candidate) =>
      _candidates(callId).add({
        'fromUid': _uid,
        'candidate': candidate.candidate,
        'sdpMid': candidate.mid,
        'sdpMLineIndex': candidate.lineIndex,
      });

  Stream<CallCandidate> watchPeerCandidates(String callId, String peerUid) =>
      _candidates(callId)
          .where('fromUid', isEqualTo: peerUid)
          .snapshots()
          .expand((snapshot) => snapshot.docChanges)
          .where((change) => change.type == DocumentChangeType.added)
          .map((change) {
            final data = change.doc.data()!;
            return (
              candidate: data['candidate'] as String,
              mid: data['sdpMid'] as String?,
              lineIndex: data['sdpMLineIndex'] as int?,
            );
          });

  Future<void> deleteMyCandidates(String callId) async {
    final mine = await _candidates(
      callId,
    ).where('fromUid', isEqualTo: _uid).get();
    for (final document in mine.docs) {
      await document.reference.delete();
    }
  }
}
