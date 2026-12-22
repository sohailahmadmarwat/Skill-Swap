import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'app_activity.dart';
import 'call_service.dart';
import 'cloud_firestore_services.dart';
import 'device_bridge.dart';
import 'incoming_calls.dart';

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

  /// True once the other phone has received the call and is ringing. Until
  /// then the caller sees "Calling", not "Ringing".
  bool get peerReached => true;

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

/// Android options that bypass vendor MediaCodec hardware encoders/decoders,
/// which on some phones mishandle full/limited YUV colour ranges and cause
/// harsh high contrast. Passing both `forceSWCodec: true` and an empty
/// `forceSWCodecList` ensures `flutter_webrtc` advertises and uses only the
/// built-in software codecs (VP8/VP9/AV1) instead of falling back to hardware
/// H.264.
const androidWebRtcOptions = <String, dynamic>{
  'forceSWCodec': true,
  'forceSWCodecList': <String>[],
};

/// STUN is enough on most networks. Some school and mobile networks block
/// direct connections and need a TURN relay, set at build time.
Map<String, dynamic> get _rtcConfiguration => {
  'iceServers': [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun1.l.google.com:19302'},
    if (_turnUrl.isNotEmpty)
      {
        'urls': _turnUrl,
        'username': _turnUsername,
        'credential': _turnCredential,
      },
  ],
};

/// Video normally starts small and blurred and takes many seconds to improve.
/// This starts it at 600 kbps, enough for a clear face. A slower connection is
/// still noticed within about a second and the picture adapts to it.
String startSharp(String sdp) {
  const start = 'x-google-start-bitrate=600';
  final lines = sdp.split('\r\n');
  final codecs = {
    for (final line in lines)
      if (RegExp(r'^a=rtpmap:(\d+) (VP8|VP9|H264|AV1)/').firstMatch(line)
          case final match?)
        match.group(1)!,
  };
  final result = <String>[];
  for (final line in lines) {
    final format = RegExp(r'^a=fmtp:(\d+) ').firstMatch(line)?.group(1);
    result.add(codecs.remove(format) ? '$line;$start' : line);
  }
  // Codecs without a line of their own, such as VP8, get one.
  return [
    for (final line in result) ...[
      line,
      if (RegExp(r'^a=rtpmap:(\d+) ').firstMatch(line)?.group(1)
          case final codec? when codecs.contains(codec))
        'a=fmtp:$codec $start',
    ],
  ].join('\r\n');
}

/// Returns the outgoing bitrate (bits/s) of the active ICE candidate pair, or
/// null when WebRTC has not measured one yet.
num? availableOutgoingBitrate(Iterable<StatsReport> reports) {
  num? fallback;
  for (final report in reports) {
    if (report.type != 'candidate-pair') continue;
    final speed = report.values['availableOutgoingBitrate'];
    if (speed is! num || speed <= 0) continue;
    if (report.values['state'] == 'succeeded' &&
        report.values['nominated'] != false) {
      return speed;
    }
    fallback ??= speed;
  }
  return fallback;
}

/// How the camera is sent. A smaller picture that gets enough data looks
/// clearer than a large one that does not, so the size follows the connection.
/// 24 pictures a second also give the camera more light than 30 do.
enum CameraQuality {
  high(720, 24, 1200000),
  good(540, 24, 800000),
  low(360, 20, 400000),
  poor(270, 15, 200000);

  const CameraQuality(this.shortSide, this.framesPerSecond, this.maxBitrate);

  final int shortSide;
  final int framesPerSecond;
  final int maxBitrate;

  double scaleFor(double cameraShortSide) =>
      math.max(1, cameraShortSide / shortSide);

  /// Going back up needs some room, so it does not switch back and forth.
  static CameraQuality forSpeed(num bitsPerSecond, CameraQuality now) {
    bool fits(CameraQuality quality, int stay, int enter) =>
        bitsPerSecond >= (now.index <= quality.index ? stay : enter);
    if (fits(high, 1000000, 1300000)) return high;
    if (fits(good, 500000, 650000)) return good;
    if (fits(low, 250000, 350000)) return low;
    return poor;
  }
}

/// How a shared screen is sent. Slower connections get fewer pictures rather
/// than blurred ones.
enum ScreenQuality {
  full(1080, 15, 5000000),
  medium(720, 12, 2500000),
  slow(720, 5, 1200000);

  const ScreenQuality(this.shortSide, this.framesPerSecond, this.maxBitrate);

  final int shortSide;
  final int framesPerSecond;
  final int maxBitrate;

  double scaleFor(double screenShortSide) =>
      math.max(1, screenShortSide / shortSide);

  /// Going back up needs some room, so it does not switch back and forth.
  static ScreenQuality forSpeed(num bitsPerSecond, ScreenQuality now) {
    if (bitsPerSecond >= (now == full ? 1500000 : 2000000)) return full;
    if (bitsPerSecond >= (now == slow ? 900000 : 600000)) return medium;
    return slow;
  }
}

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
    IncomingCalls.instance.addListener(_onPhoneAnswer);
    // Answered on the phone's call screen before this one opened.
    scheduleMicrotask(_onPhoneAnswer);
    _ringTimer = Timer(
      // Slightly later than the caller, who normally reports it.
      Call.ringTime + const Duration(seconds: 3),
      () => _finish('You missed this call.', status: CallStatus.missed),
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
  bool _ringingStopped = false;
  bool _disposed = false;
  bool _peerReached = false;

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
  Timer? _qualityTimer;
  CameraQuality _cameraQuality = CameraQuality.good;
  ScreenQuality? _screenQuality;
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
  bool get peerReached => _incoming != null || _peerReached;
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

  /// Accept or Decline on the phone's own call screen.
  void _onPhoneAnswer() {
    if (_phase != CallPhase.incoming) return;
    if (IncomingCalls.instance.isAccepted(_callId)) unawaited(start());
    if (IncomingCalls.instance.isDeclined(_callId)) unawaited(decline());
  }

  /// Once, as soon as the call is answered, declined or given up.
  void _stopRinging() {
    if (_incoming == null || _ringingStopped) return;
    _ringingStopped = true;
    IncomingCalls.instance.removeListener(_onPhoneAnswer);
    unawaited(_ignoreErrors(IncomingCalls.instance.stop(_incoming.id)));
  }

  void _setPhase(CallPhase value) {
    if (_over) return;
    _phase = value;
    notifyListeners();
  }

  @override
  Widget? buildLocalVideo() {
    final renderer = _localRenderer;
    if (!video || renderer == null || _cameraOff || sharingScreen) return null;
    return ColoredBox(
      color: const Color(0xFF000000),
      child: RTCVideoView(
        renderer,
        mirror: true,
        filterQuality: FilterQuality.medium,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
      ),
    );
  }

  @override
  Widget? buildRemoteVideo() {
    final renderer = _remoteRenderer;
    if (!video || renderer == null || _phase != CallPhase.connected) {
      return null;
    }
    return ColoredBox(
      color: const Color(0xFF000000),
      child: OrientationBuilder(
        // A shared screen is shown whole, so nothing at the edges is lost. So is
        // a phone camera on a wide screen, where filling it shows half a face.
        builder: (context, orientation) => RTCVideoView(
          renderer,
          filterQuality: FilterQuality.medium,
          objectFit: _peerSharingScreen || orientation == Orientation.landscape
              ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
              : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        ),
      ),
    );
  }

  @override
  Future<void> start() async {
    if (_started || _over) return;
    _started = true;
    _ringTimer?.cancel();
    _stopRinging();
    _setPhase(CallPhase.preparing);
    try {
      if (DeviceBridge.isAndroid) {
        await WebRTC.initialize(options: androidWebRtcOptions);
      }
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': video
            ? {
                'facingMode': 'user',
                'width': {'ideal': 1280},
                'height': {'ideal': 720},
                'frameRate': {'ideal': 24},
              }
            : false,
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
      if (_over) await _release();
    } catch (error) {
      debugPrint('Call set-up failed: $error');
      if (_over) return _release();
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
            if (!sharingScreen) unawaited(_ignoreErrors(_sendCamera()));
            if (video) {
              _qualityTimer ??= Timer.periodic(
                const Duration(seconds: 4),
                (_) => unawaited(_ignoreErrors(_adaptQuality())),
              );
            }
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
    // Tells the other side about a shared screen and about hanging up, without
    // waiting for the server. Both sides open the same channel, so an older app
    // version simply ignores it.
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
        if (message.text == 'bye') {
          // Both save the result; the first one counts.
          unawaited(hangUp());
          return;
        }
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
      // Android ignores the size and always captures the whole screen.
      'video': kIsWeb
          ? {
              'width': {'ideal': 1920},
              'height': {'ideal': 1080},
              'frameRate': {'ideal': 15, 'max': 30},
            }
          : true,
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
    await _ignoreErrors(_sendScreen(ScreenQuality.full));
    _announceScreen();
    notifyListeners();
  }

  Future<void> _sendCamera() async {
    final camera = _localStream?.getVideoTracks();
    if (camera == null || camera.isEmpty) return;
    await _tune(
      maxBitrate: _cameraQuality.maxBitrate,
      maxFramerate: _cameraQuality.framesPerSecond,
      scaleDownBy: _cameraQuality.scaleFor(_shortSide(camera.first) ?? 720),
      prefer: RTCDegradationPreference.BALANCED,
    );
  }

  /// Text must stay readable when the shared screen changes. The normal video
  /// settings keep the movement smooth and blur the picture instead, so this
  /// sends fewer pictures with more data in each.
  Future<void> _sendScreen(ScreenQuality quality) async {
    if (_screenStream == null || quality == _screenQuality) return;
    _screenQuality = quality;
    await _tune(
      maxBitrate: quality.maxBitrate,
      maxFramerate: quality.framesPerSecond,
      scaleDownBy: quality.scaleFor(_screenShortSide()),
      prefer: RTCDegradationPreference.MAINTAIN_RESOLUTION,
    );
  }

  double _screenShortSide() {
    if (kIsWeb) {
      return _shortSide(_screenStream!.getVideoTracks().first) ?? 1080;
    }
    final views = WidgetsBinding.instance.platformDispatcher.views;
    return views.isEmpty ? 1080 : views.first.physicalSize.shortestSide;
  }

  static double? _shortSide(MediaStreamTrack track) {
    final settings = track.getSettings();
    final width = settings['width'], height = settings['height'];
    return width is num && height is num
        ? math.min(width, height).toDouble()
        : null;
  }

  Future<void> _adaptQuality() async {
    final peer = _peer;
    if (peer == null) return;
    final speed = availableOutgoingBitrate(await peer.getStats());
    if (speed == null) return;
    if (sharingScreen) {
      await _sendScreen(
        ScreenQuality.forSpeed(speed, _screenQuality ?? ScreenQuality.full),
      );
      return;
    }
    final quality = CameraQuality.forSpeed(speed, _cameraQuality);
    if (quality == _cameraQuality) return;
    _cameraQuality = quality;
    await _sendCamera();
  }

  Future<void> _tune({
    required int maxBitrate,
    required int maxFramerate,
    required double scaleDownBy,
    required RTCDegradationPreference prefer,
  }) async {
    final sender = _videoSender;
    if (sender == null) return;
    final parameters = sender.parameters;
    final encodings = parameters.encodings;
    if (encodings == null || encodings.isEmpty) return;
    encodings.first
      ..maxBitrate = maxBitrate
      ..maxFramerate = maxFramerate
      ..scaleResolutionDownBy = scaleDownBy;
    parameters.degradationPreference = prefer;
    await sender.setParameters(parameters);
  }

  Future<void> _stopScreen() async {
    final stream = _screenStream;
    _screenStream = null;
    _screenQuality = null;
    if (!_over) {
      final camera = _localStream?.getVideoTracks();
      if (stream != null && camera != null && camera.isNotEmpty) {
        await _ignoreErrors(
          _videoSender?.replaceTrack(camera.first) ?? Future<void>.value(),
        );
        await _ignoreErrors(_sendCamera());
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
    if (AppActivity.instance.conversation(requestId) == null) {
      await _firestore!.ensureConversationForAcceptedRequest(requestId);
    }
    final offer = await _peer!.createOffer();
    await _peer!.setLocalDescription(offer);
    if (video && !sharingScreen) unawaited(_ignoreErrors(_sendCamera()));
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
      await _ignoreErrors(_calls.finishCall(callId, CallStatus.missed));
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
      RTCSessionDescription(startSharp(call.offer), 'offer'),
    );
    final answer = await _peer!.createAnswer();
    await _peer!.setLocalDescription(answer);
    if (video && !sharingScreen) unawaited(_ignoreErrors(_sendCamera()));
    if (_over) return;
    await _calls.answerCall(call.id, answer.sdp!);
    _setPhase(CallPhase.connecting);
    _startConnectTimer();
    await _acceptCandidates(call.id);
  }

  void _watchStatus(String callId) {
    _statusSubscription = _calls.watchCall(callId).listen((call) {
      if (call == null || _over) return;
      if (call.reached && !_peerReached) {
        _peerReached = true;
        notifyListeners();
      }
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
        RTCSessionDescription(startSharp(call.answer), 'answer'),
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
    _stopRinging();
    notifyListeners();
    final since = _connectedAt;
    final length = since == null
        ? Duration.zero
        : DateTime.now().difference(since);
    // Sound stops now. Saving the result can take seconds on a slow network.
    final released = _release();
    final callId = _callId;
    if (callId != null) {
      if (status != null) {
        // A call that was never answered is a missed call for the other side,
        // also when the caller gave up before the time was over.
        final unanswered =
            _incoming == null && !_remoteReady && status == CallStatus.ended;
        await _ignoreErrors(
          _calls.finishCall(
            callId,
            unanswered ? CallStatus.missed : status,
            length: length,
          ),
        );
      }
      if (_started) await _ignoreErrors(_calls.deleteMyCandidates(callId));
    }
    await released;
  }

  Future<void> _release() async {
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _qualityTimer?.cancel();
    final local = _localStream;
    final peer = _peer;
    final channel = _screenChannel;
    final renderers = [_localRenderer, _remoteRenderer];
    final remote = _remoteRenderer?.srcObject;
    _videoSender = null;
    _screenChannel = null;
    _peer = null;
    _localStream = null;
    _localRenderer = null;
    _remoteRenderer = null;
    final tracks = [...?local?.getTracks(), ...?remote?.getTracks()];
    // Silence both directions before anything that has to wait.
    for (final track in tracks) {
      track.enabled = false;
    }
    await Future.wait([
      for (final track in tracks) _ignoreErrors(track.stop()),
      if (peer != null) _ignoreErrors(_sayGoodbye(peer, channel)),
    ]);
    await _ignoreErrors(_statusSubscription?.cancel() ?? Future<void>.value());
    await _ignoreErrors(
      _candidateSubscription?.cancel() ?? Future<void>.value(),
    );
    if (video) await _stopScreen();
    if (!_disposed) notifyListeners();
    if (local != null) await _ignoreErrors(local.dispose());
    for (final renderer in renderers) {
      if (renderer == null) continue;
      renderer.srcObject = null;
      await _ignoreErrors(renderer.dispose());
    }
    await _ignoreErrors(WakelockPlus.disable());
    if (_incoming != null) {
      await _ignoreErrors(IncomingCalls.instance.finished());
    }
  }

  static Future<void> _sayGoodbye(
    RTCPeerConnection peer,
    RTCDataChannel? channel,
  ) async {
    if (channel?.state == RTCDataChannelState.RTCDataChannelOpen) {
      await _ignoreErrors(channel!.send(RTCDataChannelMessage('bye')));
      // Closing at once would drop the message.
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    await peer.close();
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
