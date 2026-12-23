import 'dart:async';

import 'package:flutter/material.dart';

import '../models/student.dart';
import '../models/swap_request.dart';
import '../services/app_activity.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';
import 'confirm_dialog.dart';

/// The one button between two students. It follows their request everywhere:
/// Connect, Pending, Respond or Message.
class ConnectButton extends StatefulWidget {
  const ConnectButton({
    super.key,
    required this.student,
    this.expanded = false,
    this.onOpen,
    this.firestoreService,
  });

  final Student student;

  /// Full width, for a profile or a match.
  final bool expanded;

  /// Runs before leaving the screen, for example to remember a search.
  final VoidCallback? onOpen;
  final CloudFirestoreService? firestoreService;

  @override
  State<ConnectButton> createState() => _ConnectButtonState();
}

class _ConnectButtonState extends State<ConnectButton> {
  bool _busy = false;

  String get _name => widget.student.name;

  CloudFirestoreService get _service =>
      widget.firestoreService ?? CloudFirestoreService();

  Future<void> _run(
    Future<void> Function() action, {
    required String done,
    required String failing,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    String message = done;
    try {
      await action();
    } catch (error) {
      message = friendlyError(error, action: failing);
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancel(SwapRequest request) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Cancel this request?',
      message:
          '$_name will no longer see it. You can send a new request later.',
      confirmLabel: 'Cancel request',
      cancelLabel: 'Keep request',
    );
    if (!confirmed || !mounted) return;
    await _run(
      () => _service.withdrawSwapRequest(request.id),
      done: 'Request cancelled.',
      failing: 'cancel the request',
    );
  }

  Future<void> _respond(SwapRequest request) async {
    final accept = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => _RespondSheet(name: _name, request: request),
    );
    if (accept == null || !mounted) return;
    if (!accept) {
      await _run(
        () => _service.rejectSwapRequest(request.id),
        done: 'Request declined.',
        failing: 'decline the request',
      );
      return;
    }
    await _run(
      () async {
        await _service.acceptSwapRequest(request.id);
        await _service.ensureConversationForAcceptedRequest(request.id);
      },
      done: 'You and $_name are connected. Say hello!',
      failing: 'accept the request',
    );
  }

  void _open(String route, Object argument) {
    widget.onOpen?.call();
    unawaited(Navigator.pushNamed<void>(context, route, arguments: argument));
  }

  /// Chooses the text, icon and action that fit the current request.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppActivity.instance,
    builder: (context, _) {
      final request = AppActivity.instance.requestWith(widget.student.id);
      final (label, icon, hint, onPressed) = switch (AppActivity.instance
          .relationWith(widget.student.id)) {
        Relation.none => (
          'Connect',
          Icons.person_add_alt_1_outlined,
          'Send request to $_name',
          () => _open('/request', widget.student),
        ),
        Relation.pending => (
          'Pending',
          Icons.hourglass_top_rounded,
          'Request to $_name is pending. Tap to cancel it',
          () => unawaited(_cancel(request!)),
        ),
        Relation.respond => (
          'Respond',
          Icons.mark_email_unread_outlined,
          '$_name wants to swap skills. Accept or decline',
          () => unawaited(_respond(request!)),
        ),
        Relation.connected => (
          'Message',
          Icons.chat_bubble_outline,
          'Message $_name',
          () => _open('/chat', request!.id),
        ),
      };
      final pending = label == 'Pending';
      return Semantics(
        button: true,
        enabled: !_busy,
        label: hint,
        // The label replaces the button's own, so the action is repeated here
        // for screen readers.
        onTap: _busy ? null : onPressed,
        excludeSemantics: true,
        child: SizedBox(
          width: widget.expanded ? double.infinity : null,
          height: widget.expanded ? 52 : 48,
          // The button
          child: OutlinedButton.icon(
            onPressed: _busy ? null : onPressed,
            style: OutlinedButton.styleFrom(
              backgroundColor: pending ? null : AppColors.primary,
              foregroundColor: pending ? AppColors.accent : AppColors.onPrimary,
              side: BorderSide(
                color: pending ? AppColors.accent : AppColors.primary,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              textStyle: TextStyle(
                fontFamily: 'Poppins',
                fontSize: widget.expanded ? 15 : 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            // Spinner while busy, otherwise the icon
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(icon, size: widget.expanded ? 20 : 17),
            label: Text(label),
          ),
        ),
      );
    },
  );
}

/// Bottom sheet to answer a request: Accept or Decline.
class _RespondSheet extends StatelessWidget {
  const _RespondSheet({required this.name, required this.request});

  final String name;
  final SwapRequest request;

  @override
  Widget build(BuildContext context) {
    final note = request.message?.trim() ?? '';
    // The sheet
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Who sent the request
            Text(
              NotificationText.request(name),
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text('They teach: ${request.offeredSkill}'),
            Text('You teach: ${request.requestedSkill}'),
            if (note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(note, style: TextStyle(color: AppColors.textSecondary)),
            ],
            const SizedBox(height: 20),
            // The two buttons
            Row(
              children: [
                Expanded(
                  // "Decline" button
                  child: OutlinedButton(
                    key: const ValueKey('respondDecline'),
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  // "Accept" button
                  child: ElevatedButton(
                    key: const ValueKey('respondAccept'),
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Accept'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
