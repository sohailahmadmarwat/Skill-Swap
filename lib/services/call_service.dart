import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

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
  );

  /// After this long without an answer, a call counts as missed.
  static const ringTime = Duration(seconds: 45);

  final String id;
  final String requestId;
  final String callerUid;
  final String calleeUid;
  final bool video;
  final CallStatus status;
  final String offer;
  final String answer;
  final DateTime createdAt;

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
    return document.id;
  }

  Future<void> answerCall(String callId, String answer) =>
      _calls.doc(callId).update({
        'status': CallStatus.active.name,
        'answer': answer,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// Finishes the call and erases the connection details, which contain
  /// network addresses.
  Future<void> finishCall(String callId, CallStatus status) =>
      _calls.doc(callId).update({
        'status': status.name,
        'offer': '',
        'answer': '',
        'updatedAt': FieldValue.serverTimestamp(),
      });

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
