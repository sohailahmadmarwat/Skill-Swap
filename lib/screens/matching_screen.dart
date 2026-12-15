import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/student.dart';
import '../models/user_session.dart';
import '../services/cloud_firestore_services.dart';
import '../services/user_preferences.dart';
import '../theme/colors.dart';
import '../widgets/user_avatar.dart';
import '../utils/skill_names.dart';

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
    return service.watchPublicProfiles();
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

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Mutual Matches',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return RefreshIndicator(
              onRefresh: _refreshProfiles,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.accentGold.withValues(
                                  alpha: 0.15,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.auto_awesome,
                                color: AppColors.accentGold,
                                size: 28,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              matches.isNotEmpty
                                  ? "It's a Match!"
                                  : 'Find Your Skill Matches',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              matches.isNotEmpty
                                  ? 'You both have skills to exchange'
                                  : 'Students who teach what you want to learn and want what you teach',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 20),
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

  Widget _buildLoadingNotice() => const Padding(
    padding: EdgeInsets.symmetric(vertical: 36),
    child: Center(
      child: CircularProgressIndicator(color: AppColors.accentCyan),
    ),
  );

  Widget _buildErrorNotice() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Column(
      children: [
        Text(
          _loadError!,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _refreshProfiles,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
        ),
      ],
    ),
  );

  Widget _buildEmptyNotice(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
    child: Column(
      children: [
        const Icon(
          Icons.people_outline_rounded,
          color: AppColors.textMuted,
          size: 44,
        ),
        const SizedBox(height: 12),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
        ),
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: onAction,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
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
        TextButton.icon(
          onPressed: _refreshProfiles,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Refresh profiles'),
        ),
      ],
    ),
  );

  Widget _buildMatchCard(Student user, _StudentSkillMatch match) {
    final student = match.student;
    void openProfile() => _openStudentProfile(student);

    return Padding(
      key: ValueKey('skill-match-${student.id}'),
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildStudentAvatar(
                user,
                _skillsSummary(_teachingSkills(user).values.toList()),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.5),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.swap_horiz_rounded,
                    color: Colors.white,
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
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: AppColors.glassBoxDecoration(radius: 18),
            child: Column(
              children: [
                const Text(
                  'Your skills match!',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                _buildMatchRow(
                  icon: Icons.check_circle_rounded,
                  color: AppColors.accentCyan,
                  text: 'You can learn: ${match.skillsToLearn.join(', ')}',
                ),
                const SizedBox(height: 8),
                _buildMatchRow(
                  icon: Icons.check_circle_rounded,
                  color: AppColors.accentPink,
                  text: 'You can teach: ${match.skillsToTeach.join(', ')}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.4),
                    blurRadius: 14,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: ElevatedButton.icon(
                key: ValueKey('matchingSendRequest-${student.id}'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => Navigator.pushNamed(
                  context,
                  '/request',
                  arguments: student,
                ),
                icon: const Icon(
                  Icons.swap_horiz_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                label: const Text(
                  'Send Swap Request',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x80161536),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: ElevatedButton(
                key: ValueKey('matchingChatDisabled-${student.id}'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  disabledForegroundColor: AppColors.textSecondary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: null,
                child: const Text(
                  'Chat after request acceptance',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xB3161536),
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0x9938E8FF), width: 1.3),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: openProfile,
              child: const Text(
                'View Profile',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudentAvatar(
    Student student,
    String skillSummary, {
    VoidCallback? onTap,
  }) {
    return SizedBox(
      width: 112,
      child: Column(
        children: [
          UserAvatar(
            name: student.name,
            image: student.image,
            radius: 32,
            showGlow: true,
            onTap: onTap,
          ),
          const SizedBox(height: 6),
          GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 112),
              child: Column(
                children: [
                  Text(
                    student.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    skillSummary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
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
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
