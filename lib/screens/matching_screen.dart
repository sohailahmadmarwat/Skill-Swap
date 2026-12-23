import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/student.dart';
import '../models/user_session.dart';
import '../services/cloud_firestore_services.dart';
import '../services/user_preferences.dart';
import '../theme/colors.dart';
import '../widgets/connect_button.dart';
import '../widgets/user_avatar.dart';
import '../utils/skill_names.dart';
import '../widgets/page_frame.dart';

/// Mutual Matches: students who teach what you want to learn and want to learn
/// what you teach.
class MatchingScreen extends StatefulWidget {
  const MatchingScreen({
    super.key,
    this.firestoreService,
    this.profilesStreamFactory,
  });

  final CloudFirestoreService? firestoreService;
  final Stream<List<Student>> Function()? profilesStreamFactory;

  @override
  State<MatchingScreen> createState() => _MatchingScreenState();
}

/// The skills two students can exchange.
class _StudentSkillMatch {
  const _StudentSkillMatch({
    required this.student,
    required this.skillsToLearn,
    required this.skillsToTeach,
  });

  final Student student;
  final List<String> skillsToLearn;
  final List<String> skillsToTeach;
}

class _MatchingScreenState extends State<MatchingScreen> {
  final List<Student> _profiles = [];
  StreamSubscription<List<Student>>? _profilesSubscription;
  Completer<void>? _refreshCompleter;
  CloudFirestoreService? _firestoreService;
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _loadError;

  void _onBlockedListChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    UserPreferences.instance.addListener(_onBlockedListChanged);
    unawaited(UserPreferences.instance.ensureLoaded());
    _subscribeToProfiles();
  }

  @override
  void dispose() {
    UserPreferences.instance.removeListener(_onBlockedListChanged);
    unawaited(_profilesSubscription?.cancel());
    super.dispose();
  }

  Stream<List<Student>> _createProfilesStream() {
    final streamFactory = widget.profilesStreamFactory;
    if (streamFactory != null) return streamFactory();

    final service =
        widget.firestoreService ??
        (_firestoreService ??= CloudFirestoreService());
    return Stream.fromFuture(service.getAllStudents(refresh: _isRefreshing));
  }

  void _subscribeToProfiles() {
    _profilesSubscription = _createProfilesStream().listen(
      (students) {
        if (!mounted) return;
        setState(() {
          _profiles
            ..clear()
            ..addAll(students);
          _isLoading = false;
          _loadError = null;
        });
        _completeRefresh();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _loadError = _profileErrorMessage(error);
        });
        _completeRefresh();
      },
    );
  }

  void _cancelProfilesSubscription() {
    final subscription = _profilesSubscription;
    _profilesSubscription = null;
    if (subscription == null) return;

    unawaited(
      subscription.cancel().catchError((Object error, StackTrace stackTrace) {
        debugPrint('Could not cancel the previous profile listener: $error');
      }),
    );
  }

  void _completeRefresh() {
    final completer = _refreshCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  String _profileErrorMessage(Object error) {
    if (error is FirebaseException) {
      return switch (error.code) {
        'permission-denied' ||
        'unauthenticated' => 'Sign in again to see skill matches.',
        'unavailable' || 'network-request-failed' =>
          'Skill matches are temporarily unavailable. Check your connection and retry.',
        _ => 'Could not load student profiles (${error.code}). Please retry.',
      };
    }
    if (error is FormatException) {
      return 'A student profile contains invalid data. Please retry later.';
    }
    return 'Could not load student profiles. Check your connection and retry.';
  }

  Future<void> _refreshProfiles() async {
    if (_isRefreshing) return;

    final completer = Completer<void>();
    _refreshCompleter = completer;
    setState(() {
      _isRefreshing = true;
      _loadError = null;
      _isLoading = _profiles.isEmpty;
    });

    try {
      _cancelProfilesSubscription();
      if (!mounted) return;
      _subscribeToProfiles();
      await completer.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          if (!mounted) return;
          setState(() {
            _isLoading = false;
            _loadError =
                'Refreshing skill matches timed out. Check your connection and retry.';
          });
        },
      );
    } finally {
      _refreshCompleter = null;
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  Map<String, String> _teachingSkills(Student student) =>
      _labelsForKeys(student.teachSkills, student.teachSkillKeys);

  Map<String, String> _learningSkills(Student student) =>
      _labelsForKeys(student.learnSkills, student.learnSkillKeys);

  Map<String, String> _labelsForKeys(List<String> labels, List<String> keys) {
    final displayByKey = <String, String>{};
    for (final label in labels) {
      try {
        displayByKey.putIfAbsent(
          skillNameKey(label),
          () => cleanSkillName(label),
        );
      } on FormatException {
        continue;
      }
    }
    return {for (final key in keys) key: displayByKey[key] ?? key};
  }

  List<String> _sharedSkills(
    Map<String, String> candidateSkills,
    Map<String, String> expectedSkills,
  ) => [
    for (final entry in candidateSkills.entries)
      if (expectedSkills.containsKey(entry.key)) entry.value,
  ];

  List<Student> get _otherProfiles {
    final currentUid = UserSession.userId;
    final profiles = _profiles
        .where(
          (profile) =>
              profile.id != null &&
              (currentUid == null || profile.id != currentUid) &&
              !UserPreferences.instance.isBlocked(profile.id),
        )
        .toList();
    profiles.sort((first, second) {
      final byName = first.name.toLowerCase().compareTo(
        second.name.toLowerCase(),
      );
      return byName != 0 ? byName : first.id!.compareTo(second.id!);
    });
    return profiles;
  }

  List<_StudentSkillMatch> _findMatches(
    Student currentUser,
    Student? requestedStudent,
  ) {
    final userId = UserSession.userId;
    if (userId == null) return const [];

    final userTeachingSkills = _teachingSkills(currentUser);
    final userLearningSkills = _learningSkills(currentUser);
    if (userTeachingSkills.isEmpty || userLearningSkills.isEmpty) {
      return const [];
    }

    final matches = <_StudentSkillMatch>[];
    for (final student in _otherProfiles) {
      if (requestedStudent != null && student.id != requestedStudent.id) {
        continue;
      }

      final skillsToLearn = _sharedSkills(
        _teachingSkills(student),
        userLearningSkills,
      );
      final skillsToTeach = _sharedSkills(
        _learningSkills(student),
        userTeachingSkills,
      );

      if (skillsToLearn.isEmpty || skillsToTeach.isEmpty) continue;
      matches.add(
        _StudentSkillMatch(
          student: student,
          skillsToLearn: skillsToLearn,
          skillsToTeach: skillsToTeach,
        ),
      );
    }
    return matches;
  }

  Student? _requestedStudent(BuildContext context) {
    final arguments = ModalRoute.of(context)?.settings.arguments;
    return arguments is Student ? arguments : null;
  }

  void _openStudentProfile(Student student) {
    Navigator.pushNamed(context, '/student-detail', arguments: student);
  }

  String _skillsSummary(List<String> skills) {
    if (skills.isEmpty) return 'No skills listed';
    final visibleSkills = skills.take(2).join(', ');
    return skills.length > 2 ? '$visibleSkills…' : visibleSkills;
  }

  @override
  Widget build(BuildContext context) {
    final user = UserSession.currentUser;
    final matches = _findMatches(user, _requestedStudent(context));

    // The whole page
    return Scaffold(
      // Top bar with back arrow and title
      appBar: AppBar(
        elevation: 0,
        title: const Text('Mutual Matches'),
        // Back arrow
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Pull down to load the profiles again
            return RefreshIndicator(
              onRefresh: _refreshProfiles,
              // Scrolls when there are several matches
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    // Keeps the page readable on a wide screen
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: PageFrame.maxWidth,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: PageFrame.margin,
                          vertical: 12,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Round icon at the top
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.accent.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.auto_awesome,
                                color: AppColors.accent,
                                size: 28,
                              ),
                            ),
                            const SizedBox(height: 12),
                            // Heading; it changes when there is a match
                            Text(
                              matches.isNotEmpty
                                  ? "It's a Match!"
                                  : 'Find Your Skill Matches',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            // Line below the heading
                            Text(
                              matches.isNotEmpty
                                  ? 'You both have skills to exchange'
                                  : 'Students who teach what you want to learn and want what you teach',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 20),
                            // Message after a failed load, with Retry
                            if (_loadError != null) _buildErrorNotice(),
                            if (_loadError == null &&
                                _isLoading &&
                                _profiles.isEmpty)
                              _buildLoadingNotice()
                            else if (_loadError == null &&
                                UserSession.userId == null)
                              _buildEmptyNotice('Sign in to see skill matches.')
                            else if (_loadError == null &&
                                (_teachingSkills(user).isEmpty ||
                                    _learningSkills(user).isEmpty))
                              _buildEmptyNotice(
                                user.teachSkillsNeedKeyRefresh ||
                                        user.learnSkillsNeedKeyRefresh
                                    ? 'Save your profile to refresh skill matching.'
                                    : 'Add teaching and learning skills to find mutual matches.',
                                actionLabel: 'Set Up My Skills',
                                onAction: () => Navigator.pushNamed(
                                  context,
                                  '/edit-profile',
                                ),
                              )
                            else if (_loadError == null &&
                                _otherProfiles.isEmpty)
                              _buildEmptyNotice(
                                'No other student profiles are available yet.',
                              )
                            else if (_loadError == null && matches.isEmpty)
                              _buildEmptyNotice(
                                _otherProfiles.any(
                                      (profile) =>
                                          profile.teachSkillsNeedKeyRefresh ||
                                          profile.learnSkillsNeedKeyRefresh,
                                    )
                                    ? 'Some profiles need to be saved again before their skills can be matched.'
                                    : 'No mutual skill matches found yet.',
                              )
                            else
                              // One card for each match
                              ...matches.map(
                                (match) => _buildMatchCard(user, match),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Loading circle.
  Widget _buildLoadingNotice() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36),
    child: Center(child: CircularProgressIndicator(color: AppColors.accent)),
  );

  /// Error text with a Retry button.
  Widget _buildErrorNotice() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Column(
      children: [
        // What went wrong
        Text(
          _loadError!,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        // "Retry" button
        OutlinedButton.icon(
          onPressed: _refreshProfiles,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
        ),
      ],
    ),
  );

  /// Shown when there is nothing to match yet, with a button that helps.
  Widget _buildEmptyNotice(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
    child: Column(
      children: [
        // Icon
        Icon(
          Icons.people_outline_rounded,
          color: AppColors.textSecondary,
          size: 44,
        ),
        const SizedBox(height: 12),
        // Explanation
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
        ),
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: 16),
          // Button to the next step, for example "Add skills"
          ElevatedButton.icon(
            onPressed: onAction,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(actionLabel),
          ),
        ],
        const SizedBox(height: 8),
        // "Refresh profiles" button
        TextButton.icon(
          onPressed: _refreshProfiles,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Refresh profiles'),
        ),
      ],
    ),
  );

  /// One match: both photos, the matching skills and the buttons.
  Widget _buildMatchCard(Student user, _StudentSkillMatch match) {
    final student = match.student;
    void openProfile() => _openStudentProfile(student);

    return Padding(
      key: ValueKey('skill-match-${student.id}'),
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        children: [
          // Your photo, the swap icon and the other student's photo
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildStudentAvatar(
                user,
                _skillsSummary(_teachingSkills(user).values.toList()),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                // Round swap icon between the photos
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.swap_horiz_rounded,
                    color: AppColors.onPrimary,
                    size: 22,
                  ),
                ),
              ),
              _buildStudentAvatar(
                student,
                _skillsSummary(_teachingSkills(student).values.toList()),
                onTap: openProfile,
              ),
            ],
          ),
          const SizedBox(height: 20),
          // Box that lists the matching skills
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: AppColors.card(radius: 18),
            child: Column(
              children: [
                // Heading of the box
                Text(
                  'Your skills match!',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                // What you can learn from them
                _buildMatchRow(
                  icon: Icons.check_circle_rounded,
                  color: AppColors.accent,
                  text: 'You can learn: ${match.skillsToLearn.join(', ')}',
                ),
                const SizedBox(height: 8),
                // What you can teach them
                _buildMatchRow(
                  icon: Icons.check_circle_rounded,
                  color: AppColors.accent,
                  text: 'You can teach: ${match.skillsToTeach.join(', ')}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          // Connect / Pending / Respond / Message button
          ConnectButton(
            key: ValueKey('matchingSendRequest-${student.id}'),
            student: student,
            expanded: true,
          ),
          const SizedBox(height: 10),
          // "View Profile" button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                backgroundColor: AppColors.surface,
                foregroundColor: AppColors.textPrimary,
                side: BorderSide(color: AppColors.primary, width: 1.3),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: openProfile,
              child: Text(
                'View Profile',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A photo with the name and the skills below. Tapping opens the profile.
  Widget _buildStudentAvatar(
    Student student,
    String skillSummary, {
    VoidCallback? onTap,
  }) {
    return SizedBox(
      width: 112,
      child: Column(
        children: [
          // Profile photo
          UserAvatar(
            name: student.name,
            image: student.image,
            radius: 32,
            onTap: onTap,
          ),
          const SizedBox(height: 6),
          // Name and skills, tappable together
          GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 112),
              child: Column(
                children: [
                  // Name
                  Text(
                    student.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // Skills
                  Text(
                    skillSummary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// One line with an icon and text inside the box of skills.
  Widget _buildMatchRow({
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return Row(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
