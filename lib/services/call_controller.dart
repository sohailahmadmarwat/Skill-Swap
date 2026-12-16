import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'call_service.dart';
import 'cloud_firestore_services.dart';
import 'device_bridge.dart';

enum CallPhase { incoming, preparing, ringing, connecting, connected, ended }

/// What the call screen needs. Widget tests provide a fake.
abstract class CallController extends ChangeNotifier {
  bool get video;
  CallPhase get phase;

  /// Why the call is over, in plain language.
  String get endMessage;
  DateTime? get connectedAt;
  bool get muted;
  bool get cameraOff;
  bool get speakerOn;
  bool get canSwitchSpeaker;

  bool get canShareScreen => false;
  bool get sharingScreen => false;
  bool get peerSharingScreen => false;

  Widget? buildLocalVideo();
  Widget? buildRemoteVideo();

  /// Places an outgoing call, or answers an incoming one.
  Future<void> start();
  Future<void> decline();
  Future<void> hangUp();
  void toggleMute();
  void toggleCamera();
  void toggleSpeaker();

  /// Starts or stops sharing. Returns what went wrong, or null.
  Future<String?> toggleScreenShare() async => null;
}

const _turnUrl = String.fromEnvironment('TURN_URL');
const _turnUsername = String.fromEnvironment('TURN_USERNAME');
const _turnCredential = String.fromEnvironment('TURN_CREDENTIAL');

/// STUN is enough on most networks. Some school and mobile networks block
/// direct connections and need a TURN relay, set at build time.
Map<String, dynamic> get _rtcConfiguration => {
  'iceServers': [
    {'urls': 'stun:stun.l.google.com:19302'},
    if (_turnUrl.isNotEmpty)
      {
        'urls': _turnUrl,
        'username': _turnUsername,
        'credential': _turnCredential,
      },
  ],
};

class WebRtcCallController extends CallController {
  WebRtcCallController.outgoing({
    required this.requestId,
    required this.peerUid,
    required this.video,
    CallService? callService,
    CloudFirestoreService? firestoreService,
  }) : _incoming = null,
       _phase = CallPhase.preparing,
       _calls = callService ?? CallService(),
       _firestore = firestoreService ?? CloudFirestoreService();

  WebRtcCallController.incoming(Call call, {CallService? callService})
    : _incoming = call,
      _callId = call.id,
      _phase = CallPhase.incoming,
      requestId = call.requestId,
      peerUid = call.callerUid,
      video = call.video,
      _calls = callService ?? CallService(),
      _firestore = null {
    _watchStatus(call.id);
    _ringTimer = Timer(
      Call.ringTime,
      () => _finish('You missed this call.', status: null),
    );
  }

  final String requestId;
  final String peerUid;
  final Call? _incoming;
  final CallService _calls;
  final CloudFirestoreService? _firestore;

  @override
  final bool video;

  String? _callId;
  CallPhase _phase;
  String _endMessage = '';
  DateTime? _connectedAt;
  bool _muted = false;
  bool _cameraOff = false;
  late bool _speakerOn = video;
  bool _started = false;
  bool _disposed = false;

  RTCPeerConnection? _peer;
  MediaStream? _localStream;
  RTCVideoRenderer? _localRenderer;
  RTCVideoRenderer? _remoteRenderer;

  /// Sends the camera picture, or the screen while it is shared.
  RTCRtpSender? _videoSender;
  MediaStream? _screenStream;
  RTCDataChannel? _screenChannel;
  bool _peerSharingScreen = false;
  bool _screenBusy = false;
  StreamSubscription<Call?>? _statusSubscription;
  StreamSubscription<CallCandidate>? _candidateSubscription;
  final List<RTCIceCandidate> _unsent = [];
  final List<RTCIceCandidate> _early = [];
  bool _remoteReady = false;
  Timer? _ringTimer;
  Timer? _connectTimer;

  @override
  CallPhase get phase => _phase;
  @override
  String get endMessage => _endMessage;
  @override
  DateTime? get connectedAt => _connectedAt;
  @override
  bool get muted => _muted;
  @override
  bool get cameraOff => _cameraOff;
  @override
  bool get speakerOn => _speakerOn;
  @override
  bool get canSwitchSpeaker =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  bool get sharingScreen => _screenStream != null;
  @override
  bool get peerSharingScreen => _peerSharingScreen;

  /// Phone browsers cannot share a screen, and iPhones need a separate app
  /// extension for it.
  @override
  bool get canShareScreen {
    if (!video || (_phase != CallPhase.connected && !sharingScreen)) {
      return false;
    }
    final phone =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    return kIsWeb ? !phone : DeviceBridge.isAndroid;
  }

  bool get _over => _disposed || _phase == CallPhase.ended;

  void _setPhase(CallPhase value) {
    if (_over) return;
    _phase = value;
    notifyListeners();
  }

  @override
  Widget? buildLocalVideo() {
    final renderer = _localRenderer;
    if (!video || renderer == null || _cameraOff || sharingScreen) return null;
    return RTCVideoView(
      renderer,
      mirror: true,
      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
    );
  }

  @override
  Widget? buildRemoteVideo() {
    final renderer = _remoteRenderer;
    if (!video || renderer == null || _phase != CallPhase.connected) {
      return null;
    }
    return OrientationBuilder(
      // A shared screen is shown whole, so nothing at the edges is lost. So is
      // a phone camera on a wide screen, where filling it shows half a face.
      builder: (context, orientation) => RTCVideoView(
        renderer,
        objectFit: _peerSharingScreen || orientation == Orientation.landscape
            ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
            : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
      ),
    );
  }

  @override
  Future<void> start() async {
    if (_started || _over) return;
    _started = true;
    _ringTimer?.cancel();
    _setPhase(CallPhase.preparing);
    try {
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': video ? {'facingMode': 'user'} : false,
      });
    } catch (error) {
      debugPrint('No microphone or camera: $error');
      await _finish(
        video
            ? 'SkillSwap needs your microphone and camera for a video call. '
                  'Allow them in your device or browser settings, then try '
                  'again, or make a voice call.'
            : 'SkillSwap needs your microphone for a call. Allow it in your '
                  'device or browser settings, then try again.',
        status: _incoming == null ? null : CallStatus.declined,
      );
      return;
    }
    if (_over) return _release();

    try {
      await _openPeerConnection();
      if (_incoming == null) {
        await _placeCall();
      } else {
        await _answer(_incoming);
      }
    } catch (error) {
      debugPrint('Call set-up failed: $error');
      await _finish(
        'The call could not be started. Check your connection and try again.',
      );
    }
  }

  Future<void> _openPeerConnection() async {
    final local = RTCVideoRenderer();
    final remote = RTCVideoRenderer();
    await local.initialize();
    await remote.initialize();
    local.srcObject = _localStream;
    _localRenderer = local;
    _remoteRenderer = remote;

    final peer = await createPeerConnection(_rtcConfiguration);
    _peer = peer;
    peer
      ..onTrack = (event) {
        if (_over || event.streams.isEmpty) return;
        remote.srcObject = event.streams.first;
        notifyListeners();
      }
      ..onIceCandidate = (candidate) {
        if (_over || (candidate.candidate ?? '').isEmpty) return;
        final callId = _callId;
        callId == null ? _unsent.add(candidate) : _send(callId, candidate);
      }
      ..onConnectionState = (state) {
        switch (state) {
          case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
            _connectTimer?.cancel();
            _connectedAt ??= DateTime.now();
            _setPhase(CallPhase.connected);
            unawaited(_ignoreErrors(WakelockPlus.enable()));
            _applySpeaker();
          case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
            // Often recovers by itself, for example when changing network.
            _setPhase(CallPhase.connecting);
            _startConnectTimer();
          case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
            unawaited(_connectionFailed());
          default:
        }
      };
    for (final track in _localStream!.getTracks()) {
      final sender = await peer.addTrack(track, _localStream!);
      if (track.kind == 'video') _videoSender = sender;
    }
    if (!video) return;
    // Tells the other side to show the whole picture. Both sides open the same
    // channel, so an older app version simply ignores it.
    final channel = await peer.createDataChannel(
      'screen',
      RTCDataChannelInit()
        ..negotiated = true
        ..id = 1,
    );
    _screenChannel = channel;
    channel
      ..onMessage = (message) {
        if (_over || message.isBinary) return;
        _peerSharingScreen = message.text == 'on';
        notifyListeners();
      }
      ..onDataChannelState = (state) {
        if (state == RTCDataChannelState.RTCDataChannelOpen && sharingScreen) {
          _announceScreen();
        }
      };
  }

  void _announceScreen() {
    final channel = _screenChannel;
    if (channel?.state != RTCDataChannelState.RTCDataChannelOpen) return;
    unawaited(
      _ignoreErrors(
        channel!.send(RTCDataChannelMessage(sharingScreen ? 'on' : 'off')),
      ),
    );
  }

  @override
  Future<String?> toggleScreenShare() async {
    if (_screenBusy || _over) return null;
    _screenBusy = true;
    try {
      sharingScreen ? await _stopScreen() : await _startScreen();
      return null;
    } catch (error) {
      debugPrint('Screen sharing: $error');
      await _ignoreErrors(_stopScreen());
      // Closing the browser's own window is a choice, not a problem.
      if ('$error'.contains('NotAllowedError')) return null;
      return 'Your screen could not be shared. The call continues as before.';
    } finally {
      _screenBusy = false;
    }
  }

  Future<void> _startScreen() async {
    final sender = _videoSender;
    if (sender == null) return;
    if (DeviceBridge.isAndroid) {
      // Android wants permission first, then the notification, then capture.
      if (!await Helper.requestCapturePermission(fullScreenOnly: true)) return;
      if (_over) return;
      await DeviceBridge.startScreenShare();
    }
    final stream = await navigator.mediaDevices.getDisplayMedia({
      'video': true,
      'audio': false,
    });
    _screenStream = stream;
    // The call may have ended while the user was choosing a window.
    if (_over) return _stopScreen();
    final track = stream.getVideoTracks().first;
    // The browser has its own Stop sharing button.
    track.onEnded = () {
      if (identical(_screenStream, stream)) unawaited(toggleScreenShare());
    };
    await sender.replaceTrack(track);
    _announceScreen();
    notifyListeners();
  }

  Future<void> _stopScreen() async {
    final stream = _screenStream;
    _screenStream = null;
    if (!_over) {
      final camera = _localStream?.getVideoTracks();
      if (stream != null && camera != null && camera.isNotEmpty) {
        await _ignoreErrors(
          _videoSender?.replaceTrack(camera.first) ?? Future<void>.value(),
        );
      }
      _announceScreen();
      notifyListeners();
    }
    for (final track in stream?.getTracks() ?? <MediaStreamTrack>[]) {
      await _ignoreErrors(track.stop());
    }
    if (stream != null) await _ignoreErrors(stream.dispose());
    if (DeviceBridge.isAndroid) {
      await _ignoreErrors(DeviceBridge.stopScreenShare());
    }
  }

  Future<void> _placeCall() async {
    await _firestore!.ensureConversationForAcceptedRequest(requestId);
    final offer = await _peer!.createOffer();
    await _peer!.setLocalDescription(offer);
    if (_over) return;
    final callId = await _calls.createCall(
      requestId: requestId,
      calleeUid: peerUid,
      video: video,
      offer: offer.sdp!,
    );
    _callId = callId;
    if (_over) {
      // Cancelled while the call was being created.
      await _ignoreErrors(_calls.finishCall(callId, CallStatus.ended));
      return;
    }
    _setPhase(CallPhase.ringing);
    for (final candidate in _unsent) {
      _send(callId, candidate);
    }
    _unsent.clear();
    _watchStatus(callId);
    _ringTimer = Timer(
      Call.ringTime,
      () => _finish(
        'No answer. You can send a message or try again later.',
        status: CallStatus.missed,
      ),
    );
  }

  Future<void> _answer(Call call) async {
    await _peer!.setRemoteDescription(
      RTCSessionDescription(call.offer, 'offer'),
    );
    final answer = await _peer!.createAnswer();
    await _peer!.setLocalDescription(answer);
    if (_over) return;
    await _calls.answerCall(call.id, answer.sdp!);
    _setPhase(CallPhase.connecting);
    _startConnectTimer();
    await _acceptCandidates(call.id);
  }

  void _watchStatus(String callId) {
    _statusSubscription = _calls.watchCall(callId).listen((call) {
      if (call == null || _over) return;
      if (call.status == CallStatus.active &&
          _incoming == null &&
          !_remoteReady &&
          _phase == CallPhase.ringing) {
        unawaited(_onAnswered(call));
      } else if (call.status.isOver) {
        unawaited(
          _finish(switch (call.status) {
            CallStatus.declined => 'They cannot talk right now.',
            CallStatus.missed => 'You missed this call.',
            _ => 'Call ended.',
          }, status: null),
        );
      }
    }, onError: (Object error) => debugPrint('Call status: $error'));
  }

  Future<void> _onAnswered(Call call) async {
    _ringTimer?.cancel();
    _setPhase(CallPhase.connecting);
    _startConnectTimer();
    try {
      await _peer!.setRemoteDescription(
        RTCSessionDescription(call.answer, 'answer'),
      );
      await _acceptCandidates(call.id);
    } catch (error) {
      debugPrint('Could not use the answer: $error');
      await _connectionFailed();
    }
  }

  Future<void> _acceptCandidates(String callId) async {
    _remoteReady = true;
    _candidateSubscription = _calls
        .watchPeerCandidates(callId, peerUid)
        .listen(
          (item) => unawaited(
            _ignoreErrors(
              _peer?.addCandidate(
                    RTCIceCandidate(item.candidate, item.mid, item.lineIndex),
                  ) ??
                  Future<void>.value(),
            ),
          ),
          onError: (Object error) => debugPrint('Call candidates: $error'),
        );
    for (final candidate in _early) {
      _send(callId, candidate);
    }
    _early.clear();
  }

  void _send(String callId, RTCIceCandidate candidate) {
    unawaited(
      _ignoreErrors(
        _calls.addCandidate(callId, (
          candidate: candidate.candidate!,
          mid: candidate.sdpMid,
          lineIndex: candidate.sdpMLineIndex,
        )),
      ),
    );
  }

  void _startConnectTimer() {
    _connectTimer?.cancel();
    _connectTimer = Timer(const Duration(seconds: 30), _connectionFailed);
  }

  Future<void> _connectionFailed() => _finish(
    'The call could not connect. Try another network (for example mobile data '
    'instead of Wi-Fi), or share a meeting link in the chat.',
  );

  @override
  Future<void> decline() =>
      _finish('Call declined.', status: CallStatus.declined);

  @override
  Future<void> hangUp() => _finish('Call ended.');

  /// [status] null means the other side already closed the call.
  Future<void> _finish(
    String message, {
    CallStatus? status = CallStatus.ended,
  }) async {
    if (_over) return;
    _endMessage = message;
    _phase = CallPhase.ended;
    notifyListeners();
    final callId = _callId;
    if (callId != null) {
      if (status != null) {
        await _ignoreErrors(_calls.finishCall(callId, status));
      }
      if (_started) await _ignoreErrors(_calls.deleteMyCandidates(callId));
    }
    await _release();
  }

  Future<void> _release() async {
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    await _statusSubscription?.cancel();
    await _candidateSubscription?.cancel();
    for (final track in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await _ignoreErrors(track.stop());
    }
    if (video) await _stopScreen();
    final peer = _peer;
    final stream = _localStream;
    _videoSender = null;
    _screenChannel = null;
    final renderers = [_localRenderer, _remoteRenderer];
    _peer = null;
    _localStream = null;
    _localRenderer = null;
    _remoteRenderer = null;
    if (!_disposed) notifyListeners();
    if (peer != null) await _ignoreErrors(peer.close());
    if (stream != null) await _ignoreErrors(stream.dispose());
    for (final renderer in renderers) {
      if (renderer == null) continue;
      renderer.srcObject = null;
      await _ignoreErrors(renderer.dispose());
    }
    await _ignoreErrors(WakelockPlus.disable());
  }

  static Future<void> _ignoreErrors(Future<void> future) async {
    try {
      await future;
    } catch (error) {
      debugPrint('Ignored call error: $error');
    }
  }

  @override
  void toggleMute() {
    _muted = !_muted;
    for (final track
        in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !_muted;
    }
    notifyListeners();
  }

  @override
  void toggleCamera() {
    _cameraOff = !_cameraOff;
    for (final track
        in _localStream?.getVideoTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !_cameraOff;
    }
    notifyListeners();
  }

  @override
  void toggleSpeaker() {
    _speakerOn = !_speakerOn;
    _applySpeaker();
    notifyListeners();
  }

  void _applySpeaker() {
    if (!canSwitchSpeaker) return;
    unawaited(_ignoreErrors(Helper.setSpeakerphoneOn(_speakerOn)));
  }

  @override
  void dispose() {
    if (!_over) unawaited(hangUp());
    _disposed = true;
    super.dispose();
  }
}
