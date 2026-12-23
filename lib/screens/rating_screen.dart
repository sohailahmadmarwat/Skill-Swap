import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/scheduled_session.dart';
import '../models/session_rating.dart';
import '../models/student.dart';
import '../models/swap_request.dart';
import '../models/user_session.dart';
import '../services/app_activity.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../widgets/page_frame.dart';
import '../widgets/user_avatar.dart';

/// What is being rated: a finished session or an accepted swap.
class RatingScreenArgs {
  const RatingScreenArgs({this.session, this.swapRequest, this.peer})
    : assert(
        session != null || swapRequest != null,
        'Provide either a scheduled session or an accepted swap request.',
      );

  final ScheduledSession? session;
  final SwapRequest? swapRequest;
  final Student? peer;

  bool get isSwap => session == null && swapRequest != null;
}

/// Ratings: a list of partners to rate, or the form for one partner.
class RatingScreen extends StatefulWidget {
  const RatingScreen({super.key, this.args, this.firestoreService});

  final RatingScreenArgs? args;
  final CloudFirestoreService? firestoreService;

  @override
  State<RatingScreen> createState() => _RatingScreenState();
}

class _RatingScreenState extends State<RatingScreen> {
  final TextEditingController _feedbackController = TextEditingController();
  final Map<String, Future<Student?>> _profileFutures = {};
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

  String? _otherUidFor(RatingScreenArgs args, String? uid) {
    if (uid == null) return null;
    final session = args.session;
    if (session != null) {
      return session.participantUids.firstWhere(
        (participant) => participant != uid,
        orElse: () => '',
      );
    }
    final request = args.swapRequest;
    if (request != null) {
      return request.senderUid == uid ? request.receiverUid : request.senderUid;
    }
    return null;
  }

  Future<Student?> _profileFor(String uid) {
    if (uid.isEmpty) return Future<Student?>.value(null);
    return _profileFutures.putIfAbsent(uid, () {
      if (widget.firestoreService == null && Firebase.apps.isEmpty) {
        return Future<Student?>.value(null);
      }
      return _firestore.getPublicProfile(uid).catchError((Object _) => null);
    });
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
      if (resolvedPeer == null) {
        final otherUid = _otherUidFor(args, uid);
        if (otherUid != null && otherUid.isNotEmpty) {
          resolvedPeer = await _firestore.getPublicProfile(otherUid);
        }
      }

      final existing = args.session != null
          ? await _firestore.getSessionRating(sessionId: args.session!.id)
          : await _firestore.getSwapRating(requestId: args.swapRequest!.id);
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
      5 => 'Outstanding experience!',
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
          _args?.isSwap == true
              ? 'You can rate this partner once the swap request is accepted.'
              : 'You can rate this session once it is completed by both participants.',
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
      if (args.session != null) {
        await _firestore.submitSessionRating(
          sessionId: args.session!.id,
          rating: _rating,
          comment: feedback.isEmpty ? null : feedback,
        );
      } else {
        await _firestore.submitSwapRating(
          requestId: args.swapRequest!.id,
          rating: _rating,
          comment: feedback.isEmpty ? null : feedback,
        );
      }
      if (!mounted) return;
      setState(() {
        _submitted = true;
        _isSubmitting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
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

  Future<void> _openTarget(RatingScreenArgs args) async {
    await Navigator.pushNamed(context, '/rating', arguments: args);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final args = _args;
    final title = args == null
        ? 'Ratings'
        : args.isSwap
        ? 'Rate Your Swap'
        : 'Rate Your Session';
    // The whole page
    return Scaffold(
      // Top bar
      appBar: AppBar(
        elevation: 0,
        title: Text(title),
        // Back arrow
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: args == null
          ? _buildRatingsHub()
          : _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.accent))
          : _buildRatingBody(args),
    );
  }

  /// The list opened from the menu: first to rate, then already rated.
  Widget _buildRatingsHub() {
    return ListenableBuilder(
      listenable: AppActivity.instance,
      builder: (context, _) {
        final activity = AppActivity.instance;
        final swaps = activity.acceptedSwaps;
        final sessions = activity.completedSessions;
        if (swaps.isEmpty && sessions.isEmpty) {
          return _buildNoSessionState();
        }

        final pendingItems = <_HubEntry>[
          for (final request in swaps)
            if (activity.myRatingForSwap(request.id) == null)
              _HubEntry.swap(request),
          for (final session in sessions)
            if (activity.myRatingForSession(session.id) == null)
              _HubEntry.session(session),
        ];
        final ratedItems = <_HubEntry>[
          for (final request in swaps)
            if (activity.myRatingForSwap(request.id) case final rating?)
              _HubEntry.swap(request, rating: rating),
          for (final session in sessions)
            if (activity.myRatingForSession(session.id) case final rating?)
              _HubEntry.session(session, rating: rating),
        ];

        // The two groups below each other
        return ListView(
          padding: const EdgeInsets.fromLTRB(
            PageFrame.margin,
            12,
            PageFrame.margin,
            28,
          ),
          children: [
            // Group 1: not rated yet
            if (pendingItems.isNotEmpty) ...[
              _hubSectionTitle('Ready to Rate (${pendingItems.length})'),
              for (final entry in pendingItems) _buildHubCard(entry),
              const SizedBox(height: 16),
            ],
            // Group 2: already rated
            if (ratedItems.isNotEmpty) ...[
              _hubSectionTitle('Submitted Ratings (${ratedItems.length})'),
              for (final entry in ratedItems) _buildHubCard(entry),
            ],
          ],
        );
      },
    );
  }

  /// Heading of a group.
  Widget _hubSectionTitle(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
  );

  /// One partner in the list: photo, name, details and Rate or the stars given.
  Widget _buildHubCard(_HubEntry entry) {
    final myUid = AppActivity.instance.uid ?? UserSession.userId;
    final otherUid = entry.otherUid(myUid);
    final rating = entry.rating;
    return FutureBuilder<Student?>(
      future: _profileFor(otherUid),
      builder: (context, snapshot) {
        final peer = snapshot.data;
        final name = peer?.name ?? 'Swap Partner';
        final subtitle = entry.session != null
            ? _sessionDateSummary(entry.session!)
            : '${entry.swapRequest!.offeredSkill}  ↔  ${entry.swapRequest!.requestedSkill}';
        final kindLabel = entry.session != null
            ? 'Completed session'
            : 'Accepted swap';
        final args = RatingScreenArgs(
          session: entry.session,
          swapRequest: entry.swapRequest,
          peer: peer,
        );
        // Card of one partner
        return Container(
          key: ValueKey('ratingHubItem-${entry.keyId}'),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: AppColors.card(radius: 18),
          child: Row(
            children: [
              // Profile photo
              UserAvatar(name: name, image: peer?.image, radius: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Name
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    // Session date, or the two skills
                    Text(
                      kindLabel,
                      style: TextStyle(
                        color: AppColors.accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    // "Completed session" or "Accepted swap"
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (rating != null)
                // Already rated: shows the stars and opens the rating
                OutlinedButton.icon(
                  key: ValueKey('ratingHubView-${entry.keyId}'),
                  onPressed: () => _openTarget(args),
                  icon: Icon(
                    Icons.star_rounded,
                    color: AppColors.accent,
                    size: 18,
                  ),
                  label: Text('${rating.rating}/5'),
                )
              else
                // "Rate" button
                ElevatedButton.icon(
                  key: ValueKey('ratingHubRate-${entry.keyId}'),
                  onPressed: () => _openTarget(args),
                  icon: const Icon(Icons.star_outline_rounded, size: 18),
                  label: const Text('Rate'),
                ),
            ],
          ),
        );
      },
    );
  }

  /// Shown when there is nobody to rate yet.
  Widget _buildNoSessionState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(PageFrame.margin),
        // Card in the middle
        child: Container(
          constraints: const BoxConstraints(maxWidth: PageFrame.maxWidth),
          padding: const EdgeInsets.all(24),
          decoration: AppColors.card(radius: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Star icon
              Icon(
                Icons.star_outline_rounded,
                color: AppColors.accent,
                size: 48,
              ),
              const SizedBox(height: 14),
              // Heading
              Text(
                'Rate After a Completed Session',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              // Explanation
              Text(
                'Once a swap request is accepted or a learning session finishes, you can leave a 1–5 star rating and feedback for your partner here.',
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
                // "Go to My Sessions" button
                child: ElevatedButton.icon(
                  key: const ValueKey('ratingGoToSessionsButton'),
                  onPressed: () =>
                      Navigator.pushReplacementNamed(context, '/schedule'),
                  icon: const Icon(Icons.event_available_outlined),
                  label: const Text('Go to My Sessions'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                // "View My Requests" button
                child: OutlinedButton.icon(
                  key: const ValueKey('ratingGoToRequestsButton'),
                  onPressed: () =>
                      Navigator.pushReplacementNamed(context, '/swap-requests'),
                  icon: const Icon(Icons.swap_horiz_rounded),
                  label: const Text('View My Requests'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The form: two photos, five stars, a comment and Submit.
  Widget _buildRatingBody(RatingScreenArgs args) {
    final session = args.session;
    final swapRequest = args.swapRequest;
    final isEligible = session != null
        ? session.isCompletedAt(DateTime.now().toUtc())
        : swapRequest!.status == SwapRequestStatus.accepted;
    final alreadyRated = _existingRating != null;
    final peerName = _peer?.name ?? 'Swap Partner';
    final canEdit =
        isEligible && !alreadyRated && !_isSubmitting && !_submitted;
    final heading = alreadyRated
        ? (args.isSwap ? 'Your Swap Rating' : 'Your Session Rating')
        : (args.isSwap
              ? 'How was your swap with $peerName?'
              : 'How was your session?');
    final subtitle = session != null
        ? _sessionDateSummary(session)
        : '${swapRequest!.offeredSkill}  ↔  ${swapRequest.requestedSkill}';
    final blockedNotice = session != null
        ? 'This session has not finished yet. Come back after the session ends to submit your rating.'
        : 'You can rate your partner once this swap request has been accepted.';

    // Scrolls when the keyboard is open
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: PageFrame.margin,
        vertical: 12,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: PageFrame.maxWidth),
          child: Column(
            children: [
              Icon(Icons.star_half_rounded, color: AppColors.accent, size: 72),
              const SizedBox(height: 16),
              // Heading
              Text(
                heading,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              // Session date, or the two skills
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              // You, the swap icon and your partner
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Column(
                      children: [
                        // Your photo
                        UserAvatar(
                          name: UserSession.currentUser.name,
                          image: UserSession.currentUser.image,
                          radius: 28,
                        ),
                        const SizedBox(height: 6),
                        // Your name
                        Text(
                          UserSession.currentUser.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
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
                    // Round swap icon
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.swap_horiz_rounded,
                        color: AppColors.primary,
                        size: 16,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Column(
                      children: [
                        // Your partner's photo
                        UserAvatar(
                          name: peerName,
                          image: _peer?.image,
                          radius: 28,
                        ),
                        const SizedBox(height: 6),
                        // Your partner's name
                        Text(
                          peerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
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
              if (!isEligible && !alreadyRated) ...[
                // Notice when rating is not possible yet
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: AppColors.card(radius: 14),
                  child: Text(
                    blockedNotice,
                    key: const ValueKey('ratingNotCompletedMessage'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.accent, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 20),
              ],
              // The five stars
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (index) {
                  final starNumber = index + 1;
                  final isFilled = starNumber <= _rating;
                  final label =
                      '$starNumber ${starNumber == 1 ? 'star' : 'stars'}';
                  // One star; also readable by screen readers
                  return Semantics(
                    button: true,
                    selected: starNumber == _rating,
                    label: label,
                    excludeSemantics: true,
                    onTap: canEdit
                        ? () => setState(() => _rating = starNumber)
                        : null,
                    // Shows "3 stars" when held or pointed at
                    child: Tooltip(
                      message: label,
                      // Makes the star tappable
                      child: InkResponse(
                        key: ValueKey('ratingStar-$starNumber'),
                        onTap: canEdit
                            ? () => setState(() => _rating = starNumber)
                            : null,
                        radius: 26,
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          // Filled when chosen, outlined otherwise
                          child: Icon(
                            isFilled
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            color: isFilled
                                ? AppColors.accent
                                : AppColors.border,
                            size: 38,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 10),
              // The rating in words, for example "Great"
              Text(
                alreadyRated
                    ? 'You rated this ${args.isSwap ? 'swap' : 'session'} $_rating/5 — ${_getRatingFeedbackText()}'
                    : _getRatingFeedbackText(),
                key: const ValueKey('ratingLabelText'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.accent,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              // Box around the comment field
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                // Comment field (optional)
                child: TextField(
                  key: const ValueKey('ratingCommentInput'),
                  controller: _feedbackController,
                  enabled: canEdit,
                  maxLines: 4,
                  maxLength: SessionRating.maxCommentLength,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: alreadyRated
                        ? 'No written comment was added.'
                        : 'Share optional feedback about what went well...',
                    hintStyle: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                    border: InputBorder.none,
                    counterStyle: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                // What went wrong
                Text(
                  _errorMessage!,
                  key: const ValueKey('ratingErrorMessage'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.error, fontSize: 13),
                ),
              ],
              const SizedBox(height: 24),
              if (alreadyRated)
                // Banner after the rating was sent
                Container(
                  key: const ValueKey('alreadyRatedBanner'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: AppColors.card(radius: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.verified_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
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
                  // "Submit Rating" button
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
                    // Spinner while sending, otherwise the button text
                    child: _isSubmitting
                        ? SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.onPrimary,
                            ),
                          )
                        : Text(
                            _errorMessage != null
                                ? 'Retry Submit'
                                : 'Submit Rating',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: canEdit
                                  ? AppColors.onPrimary
                                  : AppColors.textSecondary,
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

/// One entry of the list: a session or a swap, and the rating if there is one.
class _HubEntry {
  const _HubEntry.swap(SwapRequest request, {this.rating})
    : swapRequest = request,
      session = null;

  const _HubEntry.session(ScheduledSession item, {this.rating})
    : session = item,
      swapRequest = null;

  final SwapRequest? swapRequest;
  final ScheduledSession? session;
  final SessionRating? rating;

  String get keyId => session != null
      ? session!.id
      : SessionRating.swapSessionId(swapRequest!.id);

  String otherUid(String? myUid) {
    if (session != null) {
      return session!.participantUids.firstWhere(
        (uid) => uid != myUid,
        orElse: () => '',
      );
    }
    return swapRequest!.senderUid == myUid
        ? swapRequest!.receiverUid
        : swapRequest!.senderUid;
  }
}
