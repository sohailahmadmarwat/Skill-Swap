import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/scheduled_session.dart';
import '../models/session_rating.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../widgets/user_avatar.dart';

class RatingScreenArgs {
  const RatingScreenArgs({required this.session, this.peer});

  final ScheduledSession session;
  final Student? peer;
}

class RatingScreen extends StatefulWidget {
  const RatingScreen({super.key, this.args, this.firestoreService});

  final RatingScreenArgs? args;
  final CloudFirestoreService? firestoreService;

  @override
  State<RatingScreen> createState() => _RatingScreenState();
}

class _RatingScreenState extends State<RatingScreen> {
  final TextEditingController _feedbackController = TextEditingController();
  CloudFirestoreService? _service;
  RatingScreenArgs? _args;
  Student? _peer;
  SessionRating? _existingRating;
  bool _routeResolved = false;
  bool _isLoading = false;
  bool _isSubmitting = false;
  bool _submitted = false;
  int _rating = 5;
  String? _errorMessage;

  CloudFirestoreService get _firestore =>
      widget.firestoreService ?? (_service ??= CloudFirestoreService());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeResolved) return;
    _routeResolved = true;

    final routeArg = ModalRoute.of(context)?.settings.arguments;
    if (widget.args != null) {
      _args = widget.args;
    } else if (routeArg is RatingScreenArgs) {
      _args = routeArg;
    }

    if (_args != null) {
      _peer = _args!.peer;
      _loadContext();
    }
  }

  @override
  void dispose() {
    _feedbackController.dispose();
    super.dispose();
  }

  Future<void> _loadContext() async {
    final args = _args;
    if (args == null) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final uid = _firestore.currentUserUid ?? UserSession.userId;
      Student? resolvedPeer = _peer;
      if (resolvedPeer == null && uid != null) {
        final otherUid = args.session.participantUids.firstWhere(
          (participant) => participant != uid,
          orElse: () => '',
        );
        if (otherUid.isNotEmpty) {
          resolvedPeer = await _firestore.getPublicProfile(otherUid);
        }
      }

      final existing = await _firestore.getSessionRating(
        sessionId: args.session.id,
      );
      if (!mounted) return;
      setState(() {
        _peer = resolvedPeer;
        _existingRating = existing;
        if (existing != null) {
          _rating = existing.rating;
          _feedbackController.text = existing.comment ?? '';
        }
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = _friendlyError(error);
      });
    }
  }

  String _getRatingFeedbackText() {
    return switch (_rating) {
      5 => 'Outstanding session!',
      4 => 'Great experience!',
      3 => 'Good session',
      2 => 'Could be better',
      _ => 'Needs improvement',
    };
  }

  String _friendlyError(Object error) {
    if (error is FirebaseException) {
      return switch (error.code) {
        'permission-denied' || 'unauthenticated' =>
          'You can rate this session once it is completed by both participants.',
        'unavailable' || 'network-request-failed' =>
          'Could not connect right now. Check your internet and try again.',
        _ => 'Could not save your rating (${error.code}). Please try again.',
      };
    }
    if (error is StateError || error is ArgumentError) {
      return error.toString().replaceFirst(
        RegExp(r'^(Bad state|Invalid argument): '),
        '',
      );
    }
    return 'Could not save your rating. Please try again.';
  }

  String _sessionDateSummary(ScheduledSession session) {
    final local = session.startsAt.toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${months[local.month - 1]} ${local.day}, ${local.year} • '
        '$hour:$minute $period (${session.durationMinutes} min)';
  }

  Future<void> _submitRating() async {
    final args = _args;
    if (args == null ||
        _isSubmitting ||
        _submitted ||
        _existingRating != null) {
      return;
    }

    final feedback = _feedbackController.text.trim();
    if (feedback.length > SessionRating.maxCommentLength) {
      setState(() {
        _errorMessage =
            'Feedback must be ${SessionRating.maxCommentLength} characters or fewer.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await _firestore.submitSessionRating(
        sessionId: args.session.id,
        rating: _rating,
        comment: feedback.isEmpty ? null : feedback,
      );
      if (!mounted) return;
      setState(() {
        _submitted = true;
        _isSubmitting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.surface,
          content: Text(
            'Thank you! Your rating has been saved.',
            style: TextStyle(color: AppColors.accent),
          ),
        ),
      );
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = _friendlyError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final args = _args;
    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        title: const Text(
          'Rate Your Session',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: args == null
          ? _buildNoSessionState()
          : _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            )
          : _buildRatingBody(args.session),
    );
  }

  Widget _buildNoSessionState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(24),
          decoration: AppColors.card(radius: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.star_outline_rounded,
                color: AppColors.accent,
                size: 48,
              ),
              const SizedBox(height: 14),
              const Text(
                'Rate After a Completed Session',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Open a completed learning session from My Sessions to leave a 1–5 star rating and feedback for your swap partner.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const ValueKey('ratingGoToSessionsButton'),
                  onPressed: () =>
                      Navigator.pushReplacementNamed(context, '/schedule'),
                  icon: const Icon(Icons.event_available_outlined),
                  label: const Text('Go to My Sessions'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.textPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRatingBody(ScheduledSession session) {
    final isCompleted = session.isCompletedAt(DateTime.now().toUtc());
    final alreadyRated = _existingRating != null;
    final peerName = _peer?.name ?? 'Swap Partner';
    final canEdit =
        isCompleted && !alreadyRated && !_isSubmitting && !_submitted;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            children: [
              const Icon(
                Icons.star_half_rounded,
                color: AppColors.accent,
                size: 72,
              ),
              const SizedBox(height: 16),
              Text(
                alreadyRated ? 'Your Session Rating' : 'How was your session?',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _sessionDateSummary(session),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Column(
                      children: [
                        UserAvatar(
                          name: UserSession.currentUser.name,
                          image: UserSession.currentUser.image,
                          radius: 28,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          UserSession.currentUser.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(
                        color: AppColors.border,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.swap_horiz_rounded,
                        color: AppColors.primary,
                        size: 16,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Column(
                      children: [
                        UserAvatar(
                          name: peerName,
                          image: _peer?.image,
                          radius: 28,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          peerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (!isCompleted && !alreadyRated) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: AppColors.card(radius: 14),
                  child: const Text(
                    'This session has not finished yet. Come back after the session ends to submit your rating.',
                    key: ValueKey('ratingNotCompletedMessage'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.accent, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 20),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (index) {
                  final starNumber = index + 1;
                  final isFilled = starNumber <= _rating;
                  return Tooltip(
                    message:
                        '$starNumber ${starNumber == 1 ? 'star' : 'stars'}',
                    child: InkResponse(
                      key: ValueKey('ratingStar-$starNumber'),
                      onTap: canEdit
                          ? () => setState(() => _rating = starNumber)
                          : null,
                      radius: 26,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Icon(
                          isFilled
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          color: isFilled ? AppColors.accent : AppColors.border,
                          size: 40,
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 10),
              Text(
                alreadyRated
                    ? 'You rated this session $_rating/5 — ${_getRatingFeedbackText()}'
                    : _getRatingFeedbackText(),
                key: const ValueKey('ratingLabelText'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.accent,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: TextField(
                  key: const ValueKey('ratingCommentInput'),
                  controller: _feedbackController,
                  enabled: canEdit,
                  maxLines: 4,
                  maxLength: SessionRating.maxCommentLength,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                  ),
                  decoration: InputDecoration(
                    hintText: alreadyRated
                        ? 'No written comment was added.'
                        : 'Share optional feedback about what went well...',
                    hintStyle: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                    border: InputBorder.none,
                    counterStyle: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  key: const ValueKey('ratingErrorMessage'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.error, fontSize: 13),
                ),
              ],
              const SizedBox(height: 24),
              if (alreadyRated)
                Container(
                  key: const ValueKey('alreadyRatedBanner'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: AppColors.card(radius: 14),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.verified_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Rating submitted',
                        style: TextStyle(
                          color: AppColors.accent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  width: double.infinity,
                  height: 52,
                  decoration: BoxDecoration(
                    color: canEdit ? AppColors.primary : AppColors.border,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ElevatedButton(
                    key: const ValueKey('submitRatingButton'),
                    style: ElevatedButton.styleFrom(
                      disabledBackgroundColor: Colors.transparent,
                      disabledForegroundColor: AppColors.textSecondary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: canEdit ? _submitRating : null,
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.textPrimary,
                            ),
                          )
                        : Text(
                            _errorMessage != null
                                ? 'Retry Submit'
                                : 'Submit Rating',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                  ),
                ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}
