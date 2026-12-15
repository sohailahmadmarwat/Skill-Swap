import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/session_rating.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../services/cloud_firestore_services.dart';
import '../services/firebase_storage_service.dart';
import '../services/user_preferences.dart';
import '../theme/colors.dart';
import '../utils/skill_names.dart';
import '../widgets/profile_cover.dart';
import '../widgets/safety_actions.dart';
import '../widgets/user_avatar.dart';
import '../widgets/tap_area.dart';

// Screen 5: User Profile / Student Detail Screen.
class StudentDetailScreen extends StatefulWidget {
  final bool isMyProfile;
  final CloudFirestoreService? firestoreService;

  const StudentDetailScreen({
    super.key,
    this.isMyProfile = false,
    this.firestoreService,
  });

  @override
  State<StudentDetailScreen> createState() => _StudentDetailScreenState();
}

class _StudentDetailScreenState extends State<StudentDetailScreen> {
  StreamSubscription<List<SessionRating>>? _ratingsSubscription;
  String? _subscribedStudentId;
  List<SessionRating> _ratings = const [];
  bool _isUploadingCover = false;

  Future<void> _changeCoverPhoto() async {
    if (_isUploadingCover) return;
    if (!FirebaseStorageService.supportsCurrentPlatform) {
      _showMessage('Cover photo uploads are not supported on this platform.');
      return;
    }
    final uid = UserSession.userId;
    if (uid == null) {
      _showMessage('Please sign in before changing your cover photo.');
      return;
    }

    setState(() => _isUploadingCover = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 900,
        imageQuality: 85,
      );
      if (file == null) return;

      final coverPath = await FirebaseStorageService().uploadCoverPhoto(
        uid,
        file,
      );
      final currentUser = UserSession.currentUser;
      final cleanTeach = cleanSkillNames(currentUser.teachSkills);
      final cleanLearn = cleanSkillNames(currentUser.learnSkills);
      final updatedStudent = Student(
        id: uid,
        name: currentUser.name,
        department: currentUser.department,
        teaches: cleanTeach.isNotEmpty ? cleanTeach.first : '',
        wants: cleanLearn.isNotEmpty ? cleanLearn.first : '',
        rating: currentUser.rating,
        reviews: currentUser.reviews,
        teachSkills: cleanTeach,
        learnSkills: cleanLearn,
        teachSkillKeys: skillNameKeys(cleanTeach),
        learnSkillKeys: skillNameKeys(cleanLearn),
        bio: currentUser.bio,
        image: currentUser.image,
        coverPhoto: coverPath,
      );
      final service = widget.firestoreService ?? CloudFirestoreService();
      await service.updateUserProfile(uid, updatedStudent);
      UserSession.updateProfile(updatedStudent);
      if (!mounted) return;
      setState(() {});
      _showMessage('Cover photo updated!');
    } on FirebaseException catch (error) {
      _showMessage(
        error.message ?? 'Could not upload cover photo (${error.code}).',
      );
    } on PlatformException catch (error) {
      _showMessage(error.message ?? 'Could not open the photo picker.');
    } on FormatException catch (error) {
      _showMessage(error.message.toString());
    } on StateError catch (error) {
      _showMessage(error.message.toString());
    } on UnsupportedError catch (error) {
      _showMessage(error.message ?? 'Cover photo upload is unsupported.');
    } finally {
      if (mounted) setState(() => _isUploadingCover = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _reportStudent(Student target) =>
      SafetyActions.report(context, target, service: widget.firestoreService);

  final UserPreferences _prefs = UserPreferences.instance;

  @override
  void initState() {
    super.initState();
    _prefs.addListener(_onPreferencesChanged);
    unawaited(_prefs.ensureLoaded());
  }

  void _onPreferencesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _prefs.removeListener(_onPreferencesChanged);
    unawaited(_ratingsSubscription?.cancel());
    super.dispose();
  }

  void _ensureRatingsSubscription(String? studentId) {
    if (studentId == null || studentId.isEmpty) return;
    if (_subscribedStudentId == studentId) return;
    _subscribedStudentId = studentId;
    unawaited(_ratingsSubscription?.cancel());

    try {
      final service =
          widget.firestoreService ??
          (Firebase.apps.isNotEmpty ? CloudFirestoreService() : null);
      if (service == null) return;
      _ratingsSubscription = service.watchRatingsForStudent(studentId).listen((
        ratings,
      ) {
        if (!mounted) return;
        setState(() => _ratings = ratings);
      }, onError: (_) {});
    } catch (_) {
      // Safe fallback when viewed in widget tests without Firebase.
    }
  }

  @override
  Widget build(BuildContext context) {
    final studentArg = ModalRoute.of(context)?.settings.arguments as Student?;
    final isCurrentUser =
        UserSession.userId != null && studentArg?.id == UserSession.userId;
    final isMe = widget.isMyProfile || studentArg == null || isCurrentUser;
    final student = isMe ? UserSession.currentUser : studentArg;
    _ensureRatingsSubscription(student.id);

    final teachList = student.teachSkills.isNotEmpty
        ? student.teachSkills
        : student.teaches.trim().isEmpty
        ? const <String>[]
        : [student.teaches];
    final learnList = student.learnSkills.isNotEmpty
        ? student.learnSkills
        : student.wants.trim().isEmpty
        ? const <String>[]
        : [student.wants];

    final summary = RatingSummary.fromRatings(_ratings);
    final ratingDisplay = summary.count > 0
        ? '${summary.formattedAverage} (${summary.count})'
        : student.ratingLabel;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Top Cover Graphic with Back, Options, and Change Cover Buttons
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                ProfileCover(
                  coverPhoto: student.coverPhoto,
                  height: 180,
                  child: Stack(
                    children: [
                      Positioned(
                        right: 20,
                        bottom: 10,
                        child: Icon(
                          Icons.landscape_rounded,
                          size: 110,
                          color: Colors.white.withValues(alpha: 0.05),
                        ),
                      ),
                      SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  shape: BoxShape.circle,
                                ),
                                child: IconButton(
                                  tooltip: 'Back',
                                  icon: const Icon(
                                    Icons.arrow_back,
                                    color: Colors.white,
                                  ),
                                  onPressed: () => Navigator.pop(context),
                                ),
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  shape: BoxShape.circle,
                                ),
                                child: PopupMenuButton<String>(
                                  tooltip: 'Profile options',
                                  color: AppColors.surface,
                                  icon: const Icon(
                                    Icons.more_vert,
                                    color: Colors.white,
                                  ),
                                  onSelected: (action) async {
                                    if (action == 'edit') {
                                      await Navigator.pushNamed(
                                        context,
                                        '/edit-profile',
                                      );
                                      if (mounted) setState(() {});
                                    } else if (action == 'cover') {
                                      await _changeCoverPhoto();
                                    } else if (action == 'requests') {
                                      Navigator.pushNamed(
                                        context,
                                        '/swap-requests',
                                      );
                                    } else if (action == 'sessions') {
                                      Navigator.pushNamed(context, '/schedule');
                                    } else if (action == 'match') {
                                      Navigator.pushNamed(
                                        context,
                                        '/match',
                                        arguments: student,
                                      );
                                    } else if (action == 'request') {
                                      Navigator.pushNamed(
                                        context,
                                        '/request',
                                        arguments: student,
                                      );
                                    } else if (action == 'report') {
                                      await _reportStudent(student);
                                    } else if (action == 'block') {
                                      await SafetyActions.block(
                                        context,
                                        student,
                                      );
                                    } else if (action == 'unblock') {
                                      await SafetyActions.unblock(
                                        context,
                                        student,
                                      );
                                    }
                                  },
                                  itemBuilder: (context) => isMe
                                      ? const [
                                          PopupMenuItem(
                                            value: 'cover',
                                            child: Text('Change Cover Photo'),
                                          ),
                                          PopupMenuItem(
                                            value: 'edit',
                                            child: Text(
                                              'Edit Profile & Skills',
                                            ),
                                          ),
                                          PopupMenuItem(
                                            value: 'requests',
                                            child: Text('My Swap Requests'),
                                          ),
                                          PopupMenuItem(
                                            value: 'sessions',
                                            child: Text('My Sessions'),
                                          ),
                                        ]
                                      : [
                                          if (!_prefs.isBlocked(student.id))
                                            const PopupMenuItem(
                                              value: 'request',
                                              child: ListTile(
                                                leading: Icon(
                                                  Icons.send_rounded,
                                                ),
                                                title: Text('Send Request'),
                                              ),
                                            ),
                                          const PopupMenuItem(
                                            value: 'match',
                                            child: ListTile(
                                              leading: Icon(
                                                Icons.auto_awesome_outlined,
                                              ),
                                              title: Text('Check Mutual Match'),
                                            ),
                                          ),
                                          const PopupMenuItem(
                                            value: 'report',
                                            child: ListTile(
                                              leading: Icon(
                                                Icons.flag_outlined,
                                              ),
                                              title: Text('Report Student'),
                                            ),
                                          ),
                                          PopupMenuItem(
                                            key: const ValueKey(
                                              'blockMenuItem',
                                            ),
                                            value: _prefs.isBlocked(student.id)
                                                ? 'unblock'
                                                : 'block',
                                            child: ListTile(
                                              leading: Icon(
                                                _prefs.isBlocked(student.id)
                                                    ? Icons.lock_open_rounded
                                                    : Icons.block_rounded,
                                              ),
                                              title: Text(
                                                _prefs.isBlocked(student.id)
                                                    ? 'Unblock Student'
                                                    : 'Block Student',
                                              ),
                                            ),
                                          ),
                                        ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (isMe)
                        Positioned(
                          right: 12,
                          bottom: 2,
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: const ValueKey('changeCoverButton'),
                              borderRadius: BorderRadius.circular(20),
                              onTap: _isUploadingCover
                                  ? null
                                  : _changeCoverPhoto,
                              child: TapArea(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xCC131230),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: AppColors.accentCyan.withValues(
                                        alpha: 0.7,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_isUploadingCover)
                                        const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.accentCyan,
                                          ),
                                        )
                                      else
                                        const Icon(
                                          Icons.photo_camera_outlined,
                                          color: AppColors.accentCyan,
                                          size: 15,
                                        ),
                                      const SizedBox(width: 6),
                                      Text(
                                        _isUploadingCover
                                            ? 'Uploading...'
                                            : 'Change Cover',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  bottom: -46,
                  child: UserAvatar(
                    name: student.name,
                    image: student.image,
                    radius: 46,
                    showGlow: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 54),

            // Name & Department
            Text(
              student.name,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              student.department,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),

            if (student.bio.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  student.bio,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
            const SizedBox(height: 20),

            // Stats Counter Row
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: AppColors.glassBoxDecoration(radius: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildStatItem('${teachList.length}', 'Can Teach'),
                    Container(
                      height: 30,
                      width: 1,
                      color: AppColors.cardBorder,
                    ),
                    _buildStatItem('${learnList.length}', 'Wants to Learn'),
                    Container(
                      height: 30,
                      width: 1,
                      color: AppColors.cardBorder,
                    ),
                    _buildStatItem(ratingDisplay, 'Rating'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),

            _buildSkillsSection(
              title: isMe ? 'Skills I Can Teach' : 'Skills They Can Teach',
              skills: teachList,
              color: AppColors.primary,
              showAdd: isMe,
            ),
            const SizedBox(height: 18),

            _buildSkillsSection(
              title: isMe
                  ? 'Skills I Want to Learn'
                  : 'Skills They Want to Learn',
              skills: learnList,
              color: AppColors.accentPink,
              showAdd: isMe,
            ),

            if (_ratings.isNotEmpty) ...[
              const SizedBox(height: 22),
              _buildReviewsSection(),
            ],

            const SizedBox(height: 28),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: isMe
                  ? Column(
                      children: [
                        Container(
                          width: double.infinity,
                          height: 52,
                          decoration: BoxDecoration(
                            gradient: AppColors.primaryGradient,
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withValues(alpha: 0.4),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () async {
                              await Navigator.pushNamed(
                                context,
                                '/edit-profile',
                              );
                              if (mounted) {
                                setState(() {});
                              }
                            },
                            icon: const Icon(
                              Icons.edit_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            label: const Text(
                              'Edit Profile & Skills',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        if (_prefs.isBlocked(student.id)) ...[
                          Container(
                            key: const ValueKey('blockedBanner'),
                            padding: const EdgeInsets.all(14),
                            decoration: AppColors.glassBoxDecoration(
                              radius: 14,
                              borderColor: AppColors.accentPink,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.block_rounded,
                                  color: AppColors.accentPink,
                                  semanticLabel: 'Blocked',
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'You blocked ${student.name}. They are '
                                    'hidden from your lists and cannot get '
                                    'requests from you.',
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              key: const ValueKey('unblockButton'),
                              onPressed: () =>
                                  SafetyActions.unblock(context, student),
                              icon: const Icon(Icons.lock_open_rounded),
                              label: const Text('Unblock'),
                            ),
                          ),
                        ] else
                          // One main action; Check Mutual Match, Report and
                          // Block live in the ⋮ menu to reduce clutter.
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: AppColors.primaryGradient,
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.4,
                                    ),
                                    blurRadius: 14,
                                  ),
                                ],
                              ),
                              child: ElevatedButton.icon(
                                key: const ValueKey('profileSendRequestButton'),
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
                                  Icons.send_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                                label: const Text(
                                  'Send Request',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _buildReviewsSection() {
    final visible = _ratings.take(5).toList(growable: false);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Session Reviews (${_ratings.length})',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          for (final review in visible)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: AppColors.glassBoxDecoration(radius: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      for (var i = 0; i < 5; i++)
                        Icon(
                          i < review.rating
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          color: AppColors.accentGold,
                          size: 16,
                        ),
                      const Spacer(),
                      Text(
                        '${review.createdAt.toLocal().day.toString().padLeft(2, '0')}/'
                        '${review.createdAt.toLocal().month.toString().padLeft(2, '0')}/'
                        '${review.createdAt.toLocal().year}',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  if (review.comment != null &&
                      review.comment!.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      review.comment!,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStatItem(String value, String label) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildSkillsSection({
    required String title,
    required List<String> skills,
    required Color color,
    bool showAdd = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              if (showAdd)
                Tooltip(
                  message: 'Edit skills',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () async {
                      await Navigator.pushNamed(context, '/edit-profile');
                      if (mounted) setState(() {});
                    },
                    child: TapArea(
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.add, color: color, size: 16),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (skills.isEmpty)
            Text(
              showAdd
                  ? 'Add your skills to get matches.'
                  : 'No skills listed yet.',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: skills.map((skill) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    skill,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }
}
