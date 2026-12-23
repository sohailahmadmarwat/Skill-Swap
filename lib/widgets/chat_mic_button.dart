import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// Hold to record and let go to send, or tap once to record hands-free.
class ChatMicButton extends StatelessWidget {
  const ChatMicButton({
    super.key,
    required this.enabled,
    required this.holding,
    required this.onTap,
    required this.onHold,
    required this.onSlide,
    required this.onRelease,
  });

  final bool enabled;
  final bool holding;
  final VoidCallback onTap;
  final VoidCallback onHold;

  /// How far the finger moved, negative to the left.
  final ValueChanged<double> onSlide;
  final VoidCallback onRelease;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: enabled,
    label: 'Record a voice message',
    onTap: enabled ? onTap : null,
    excludeSemantics: true,
    // Tap, or hold and slide
    child: GestureDetector(
      onTap: enabled ? onTap : null,
      onLongPressStart: enabled ? (_) => onHold() : null,
      onLongPressMoveUpdate: (details) =>
          onSlide(details.localOffsetFromOrigin.dx),
      onLongPressEnd: (_) => onRelease(),
      onLongPressCancel: onRelease,
      // Grows a little while held
      child: AnimatedScale(
        scale: holding ? 1.35 : 1,
        duration: const Duration(milliseconds: 120),
        // Round teal background
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: enabled ? AppColors.primary : AppColors.border,
            shape: BoxShape.circle,
          ),
          // Microphone icon
          child: Icon(
            Icons.mic_rounded,
            color: enabled ? AppColors.onPrimary : AppColors.textPrimary,
            size: 23,
          ),
        ),
      ),
    ),
  );
}
