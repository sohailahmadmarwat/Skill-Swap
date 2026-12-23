import 'dart:async';

import 'package:flutter/material.dart';

import '../services/call_controller.dart';
import '../theme/colors.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/user_avatar.dart';

/// Lets the user choose voice or video, so a stray tap never starts a call.
Future<void> showCallOptions(
  BuildContext context, {
  required String requestId,
  required String peerUid,
  required String peerName,
  String? peerImage,
}) async {
  final video = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: AppColors.surface,
    // Bottom sheet with the call choices
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Title: "Call ...?"
          ListTile(
            title: Text(
              'Call $peerName?',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            subtitle: const Text('Calls are free and are not recorded.'),
          ),
          // "Video call" row
          ListTile(
            key: const ValueKey('videoCallOption'),
            leading: Icon(Icons.videocam_outlined, color: AppColors.primary),
            title: const Text('Video call'),
            onTap: () => Navigator.pop(sheetContext, true),
          ),
          // "Voice call" row
          ListTile(
            key: const ValueKey('voiceCallOption'),
            leading: Icon(Icons.call_outlined, color: AppColors.primary),
            title: const Text('Voice call'),
            onTap: () => Navigator.pop(sheetContext, false),
          ),
          // "Cancel" row
          ListTile(
            leading: const Icon(Icons.close_rounded),
            title: const Text('Cancel'),
            onTap: () => Navigator.pop(sheetContext),
          ),
        ],
      ),
    ),
  );
  if (video == null || !context.mounted || CallScreen.isOpen) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => CallScreen(
        controller: WebRtcCallController.outgoing(
          requestId: requestId,
          peerUid: peerUid,
          video: video,
        ),
        peerName: peerName,
        peerImage: peerImage,
      ),
    ),
  );
}

/// The screen of a call: ringing, connected and ended.
class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.controller,
    required this.peerName,
    this.peerImage,
  });

  /// Owned by this screen, which disposes it.
  final CallController controller;
  final String peerName;
  final String? peerImage;

  /// Only one call at a time.
  static bool isOpen = false;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  CallController get _call => widget.controller;
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    CallScreen.isOpen = true;
    _call.addListener(_refresh);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_call.phase == CallPhase.connected) _refresh();
    });
    if (_call.phase != CallPhase.incoming) unawaited(_call.start());
  }

  @override
  void dispose() {
    CallScreen.isOpen = false;
    _clock.cancel();
    _call
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  String get _status => switch (_call.phase) {
    CallPhase.incoming =>
      _call.video ? 'Incoming video call' : 'Incoming voice call',
    CallPhase.preparing => 'Calling...',
    CallPhase.ringing => _call.peerReached ? 'Ringing...' : 'Calling...',
    CallPhase.connecting => 'Connecting...',
    CallPhase.connected => 'Connected · ${_elapsed()}',
    CallPhase.ended => _call.endMessage,
  };

  String _elapsed() {
    final start = _call.connectedAt;
    final seconds = start == null
        ? 0
        : DateTime.now().difference(start).inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Future<void> _toggleScreenShare() async {
    final messenger = ScaffoldMessenger.of(context);
    final problem = await _call.toggleScreenShare();
    if (problem != null) {
      messenger.showSnackBar(SnackBar(content: Text(problem)));
    }
  }

  String? get _sharingText => _call.sharingScreen
      ? 'You are sharing your screen. ${widget.peerName} can see everything '
            'on it.'
      : _call.peerSharingScreen && _call.phase == CallPhase.connected
      ? '${widget.peerName} is sharing their screen. Zoom in to read small text.'
      : null;

  Future<void> _confirmLeave() async {
    if (_call.phase == CallPhase.incoming) {
      await _call.decline();
      return;
    }
    final leave = await showConfirmDialog(
      context,
      title: 'End this call?',
      message: 'Going back ends the call for both of you.',
      confirmLabel: 'End call',
      cancelLabel: 'Stay in call',
    );
    if (leave) await _call.hangUp();
  }

  /// One round call button with its name below. [color] fills it, for example
  /// red for End call.
  Widget _control({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
    Color? color,
    bool active = false,
    Key? key,
  }) => SizedBox(
    width: 84,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The round button
        IconButton(
          key: key,
          tooltip: label,
          onPressed: onPressed,
          iconSize: 26,
          style: IconButton.styleFrom(
            fixedSize: const Size(60, 60),
            foregroundColor: color != null
                ? AppColors.onPrimary
                : active
                ? AppColors.background
                : AppColors.textPrimary,
            backgroundColor:
                color ?? (active ? AppColors.textPrimary : AppColors.border),
          ),
          icon: Icon(icon),
        ),
        const SizedBox(height: 4),
        // Name below the button
        ExcludeSemantics(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textPrimary, fontSize: 12.5),
          ),
        ),
      ],
    ),
  );

  List<Widget> _controls() => switch (_call.phase) {
    CallPhase.incoming => [
      // Red "Decline" button
      _control(
        key: const ValueKey('declineCallButton'),
        label: 'Decline',
        icon: Icons.call_end_rounded,
        color: AppColors.danger,
        onPressed: _call.decline,
      ),
      // Teal "Accept" button
      _control(
        key: const ValueKey('answerCallButton'),
        label: 'Accept',
        icon: _call.video ? Icons.videocam_rounded : Icons.call_rounded,
        color: AppColors.primary,
        onPressed: _call.start,
      ),
    ],
    CallPhase.ended => [
      // "Close" button after the call has ended
      ElevatedButton(
        key: const ValueKey('closeCallButton'),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
    ],
    _ => [
      // "Mute" button
      _control(
        key: const ValueKey('muteButton'),
        label: _call.muted ? 'Unmute' : 'Mute',
        icon: _call.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
        active: _call.muted,
        onPressed: _call.toggleMute,
      ),
      if (_call.video)
        // "Camera on/off" button, only in a video call
        _control(
          label: _call.cameraOff ? 'Camera on' : 'Camera off',
          icon: _call.cameraOff
              ? Icons.videocam_off_rounded
              : Icons.videocam_rounded,
          active: _call.cameraOff,
          onPressed: _call.toggleCamera,
        ),
      if (_call.canSwitchSpeaker)
        // "Speaker" button, only on a phone
        _control(
          label: _call.speakerOn ? 'Speaker off' : 'Speaker on',
          icon: _call.speakerOn
              ? Icons.volume_up_rounded
              : Icons.volume_down_rounded,
          active: _call.speakerOn,
          onPressed: _call.toggleSpeaker,
        ),
      if (_call.canShareScreen)
        // "Share screen" button, only in a connected video call
        _control(
          key: const ValueKey('shareScreenButton'),
          label: _call.sharingScreen ? 'Stop sharing' : 'Share screen',
          icon: _call.sharingScreen
              ? Icons.stop_screen_share_rounded
              : Icons.screen_share_rounded,
          active: _call.sharingScreen,
          onPressed: _toggleScreenShare,
        ),
      // Red "End call" button
      _control(
        key: const ValueKey('endCallButton'),
        label: 'End call',
        icon: Icons.call_end_rounded,
        color: AppColors.danger,
        onPressed: _call.hangUp,
      ),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final remote = _call.buildRemoteVideo();
    final local = _call.buildLocalVideo();
    final sharingText = _sharingText;
    // Going back asks first, because it ends the call
    return PopScope(
      canPop: _call.phase == CallPhase.ended,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmLeave());
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        // Layers: video at the back, text and buttons on top
        body: Stack(
          fit: StackFit.expand,
          children: [
            // The other student's video or shared screen; a shared screen can
            // be zoomed
            if (remote != null)
              _call.peerSharingScreen
                  ? InteractiveViewer(maxScale: 5, child: remote)
                  : remote,
            // Everything on top of the video
            SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 24),
                  if (remote == null) ...[
                    const Spacer(),
                    // Photo of the other student, while there is no video
                    UserAvatar(
                      name: widget.peerName,
                      image: widget.peerImage,
                      radius: 56,
                    ),
                    const SizedBox(height: 20),
                  ],
                  // Name and call status, on a dark background over a video
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.background.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        // Name
                        Text(
                          widget.peerName,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Semantics(
                          // Announces changes, but not every clock tick.
                          liveRegion: _call.phase != CallPhase.connected,
                          // Ringing, Connecting, the call time or Call ended
                          child: Text(
                            _status,
                            key: const ValueKey('callStatus'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              height: 1.4,
                            ),
                          ),
                        ),
                        if (sharingText != null)
                          // Notice while someone shares their screen
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              sharingText,
                              key: const ValueKey('sharingText'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppColors.accent,
                                height: 1.4,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (local != null)
                    // Small preview of your own camera
                    Align(
                      alignment: Alignment.centerRight,
                      child: Semantics(
                        label: 'Your camera preview',
                        child: Container(
                          width: 108,
                          height: 144,
                          margin: const EdgeInsets.only(right: 16, bottom: 12),
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: local,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 28),
                    // The row of round buttons
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 12,
                      children: _controls(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
