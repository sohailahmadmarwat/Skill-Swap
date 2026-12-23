import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/session_rating.dart';
import '../models/student.dart';
import '../models/swap_request.dart';
import '../models/user_session.dart';
import '../services/app_activity.dart';
import '../services/cloud_firestore_services.dart';
import '../services/firebase_storage_service.dart';
import '../services/user_preferences.dart';
import '../theme/colors.dart';
import '../utils/skill_names.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/connect_button.dart';
import '../widgets/page_frame.dart';
import '../widgets/profile_cover.dart';
import '../widgets/safety_actions.dart';
import '../widgets/tap_area.dart';
import '../widgets/user_avatar.dart';
import 'rating_screen.dart';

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

    final summary = _ratings.isNotEmpty
        ? RatingSummary.fromRatings(_ratings)
        : AppActivity.instance.ratingSummaryFor(student.id);
    final ratingDisplay = summary.count > 0
        ? '${summary.formattedAverage} (${summary.count})'
        : student.ratingLabel;

    // The whole page
    return Scaffold(
      // Top bar with back arrow, title and the ⋮ menu
      appBar: AppBar(
        // Back arrow
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(isMe ? 'My Profile' : 'Student Profile'),
        actions: [_menu(student, isMe: isMe)],
      ),
      // Your own profile is the fourth tab, so it keeps the tab bar.
      bottomNavigationBar: isMe ? const AppBottomNav(current: 3) : null,
      // Scrolls when the profile is long
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Top Cover Graphic with Back, Options, and Change Cover Buttons
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Cover photo
                ProfileCover(
                  coverPhoto: student.coverPhoto,
                  height: 140,
                  child: Stack(
                    children: [
                      Positioned(
                        right: 20,
                        bottom: 10,
                        // Faint icon as decoration
                        child: Icon(
                          Icons.landscape_rounded,
                          size: 110,
                          color: AppColors.textPrimary.withValues(alpha: 0.05),
                        ),
                      ),
                      if (isMe)
                        // "Change Cover" button, only on your own profile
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
                                // Dark rounded background of the button
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surface,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: AppColors.accent.withValues(
                                        alpha: 0.7,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_isUploadingCover)
                                        // Spinner while the photo is uploading
                                        SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.accent,
                                          ),
                                        )
                                      else
                                        // Camera icon
                                        Icon(
                                          Icons.photo_camera_outlined,
                                          color: AppColors.primary,
                                          size: 15,
                                        ),
                                      const SizedBox(width: 6),
                                      // Button text
                                      Text(
                                        _isUploadingCover
                                            ? 'Uploading...'
                                            : 'Change Cover',
                                        style: TextStyle(
                                          color: AppColors.textPrimary,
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
                // Profile photo, half over the cover
                Positioned(
                  bottom: -46,
                  child: UserAvatar(
                    name: student.name,
                    image: student.image,
                    radius: 46,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 54),

            // Name & Department
            Text(
              student.name,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            // Department
            Text(
              student.department,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),

            if (student.bio.trim().isNotEmpty)
              // Bio
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: PageFrame.margin,
                ),
                child: Text(
                  student.bio,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
            const SizedBox(height: 20),

            // Stats Counter Row
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PageFrame.margin),
              // Card with the numbers
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: AppColors.card(radius: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildStatItem('${teachList.length}', 'Can Teach'),
                    // Thin line between two numbers
                    Container(height: 30, width: 1, color: AppColors.border),
                    _buildStatItem('${learnList.length}', 'Wants to Learn'),
                    // Thin line between two numbers
                    Container(height: 30, width: 1, color: AppColors.border),
                    _buildStatItem(ratingDisplay, 'Rating'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),

            // Skills they can teach
            _buildSkillsSection(
              title: isMe ? 'Skills I Can Teach' : 'Skills They Can Teach',
              skills: teachList,
              color: AppColors.primary,
              showAdd: isMe,
            ),
            const SizedBox(height: 18),

            // Skills they want to learn
            _buildSkillsSection(
              title: isMe
                  ? 'Skills I Want to Learn'
                  : 'Skills They Want to Learn',
              skills: learnList,
              color: AppColors.accent,
              showAdd: isMe,
            ),

            // Reviews from other students
            if (_ratings.isNotEmpty) ...[
              const SizedBox(height: 22),
              _buildReviewsSection(),
            ],

            const SizedBox(height: 28),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PageFrame.margin),
              child: isMe
                  // Own profile: the edit button
                  ? Column(
                      children: [
                        Container(
                          width: double.infinity,
                          height: 52,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          // "Edit Profile & Skills" button
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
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
                            icon: Icon(
                              Icons.edit_rounded,
                              color: AppColors.onPrimary,
                              size: 18,
                            ),
                            label: Text(
                              'Edit Profile & Skills',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: AppColors.onPrimary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  // Another student: block notice, Connect and Rate
                  : Column(
                      children: [
                        if (_prefs.isBlocked(student.id)) ...[
                          // Notice that you blocked this student
                          Container(
                            key: const ValueKey('blockedBanner'),
                            padding: const EdgeInsets.all(14),
                            decoration: AppColors.card(
                              radius: 14,
                              borderColor: AppColors.error,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.block_rounded,
                                  color: AppColors.error,
                                  semanticLabel: 'Blocked',
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  // Text of the notice
                                  child: Text(
                                    'You blocked ${student.name}. They are '
                                    'hidden from your lists and cannot get '
                                    'requests from you.',
                                    style: TextStyle(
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
                            // "Unblock" button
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
                          ConnectButton(
                            key: const ValueKey('profileSendRequestButton'),
                            student: student,
                            expanded: true,
                            firestoreService: widget.firestoreService,
                          ),
                        if (!_prefs.isBlocked(student.id))
                          // Rate button, only after an accepted swap
                          ListenableBuilder(
                            listenable: AppActivity.instance,
                            builder: (context, _) {
                              final request = AppActivity.instance.requestWith(
                                student.id,
                              );
                              if (request == null ||
                                  request.status !=
                                      SwapRequestStatus.accepted) {
                                return const SizedBox.shrink();
                              }
                              final existing = AppActivity.instance
                                  .myRatingForSwap(request.id);
                              return Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: SizedBox(
                                  width: double.infinity,
                                  height: 48,
                                  // "Rate ..." or "Rated 5/5 · View Rating"
                                  // button
                                  child: OutlinedButton.icon(
                                    key: const ValueKey(
                                      'profileRateStudentButton',
                                    ),
                                    onPressed: () => Navigator.pushNamed(
                                      context,
                                      '/rating',
                                      arguments: RatingScreenArgs(
                                        swapRequest: request,
                                        peer: student,
                                      ),
                                    ),
                                    icon: Icon(
                                      existing == null
                                          ? Icons.star_outline_rounded
                                          : Icons.star_rounded,
                                      color: AppColors.accent,
                                      size: 20,
                                    ),
                                    label: Text(
                                      existing == null
                                          ? 'Rate ${student.name}'
                                          : 'Rated ${existing.rating}/5 · View Rating',
                                    ),
                                  ),
                                ),
                              );
                            },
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

  /// The ⋮ menu. It differs for your own profile and someone else's.
  Widget _menu(
    Student student, {
    required bool isMe,
  }) => PopupMenuButton<String>(
    tooltip: 'Profile options',
    color: AppColors.surface,
    icon: Icon(Icons.more_vert, color: AppColors.textPrimary),
    onSelected: (action) async {
      if (action == 'edit') {
        await Navigator.pushNamed(context, '/edit-profile');
        if (mounted) setState(() {});
      } else if (action == 'cover') {
        await _changeCoverPhoto();
      } else if (action == 'requests') {
        Navigator.pushNamed(context, '/swap-requests');
      } else if (action == 'sessions') {
        Navigator.pushNamed(context, '/schedule');
      } else if (action == 'match') {
        Navigator.pushNamed(context, '/match', arguments: student);
      } else if (action == 'rate') {
        final request = AppActivity.instance.requestWith(student.id);
        if (request != null && request.status == SwapRequestStatus.accepted) {
          await Navigator.pushNamed(
            context,
            '/rating',
            arguments: RatingScreenArgs(swapRequest: request, peer: student),
          );
        } else {
          await Navigator.pushNamed(context, '/rating');
        }
      } else if (action == 'report') {
        await _reportStudent(student);
      } else if (action == 'block') {
        await SafetyActions.block(context, student);
      } else if (action == 'unblock') {
        await SafetyActions.unblock(context, student);
      }
    },
    itemBuilder: (context) => isMe
        ? [
            // Own profile: change the cover
            const PopupMenuItem(
              value: 'cover',
              child: Text('Change Cover Photo'),
            ),
            // Own profile: edit
            const PopupMenuItem(
              value: 'edit',
              child: Text('Edit Profile & Skills'),
            ),
            // Own profile: requests
            const PopupMenuItem(
              value: 'requests',
              child: Text('My Swap Requests'),
            ),
            // Own profile: sessions
            const PopupMenuItem(value: 'sessions', child: Text('My Sessions')),
          ]
        : [
            if (AppActivity.instance.relationWith(student.id) ==
                    Relation.connected &&
                !_prefs.isBlocked(student.id))
              // "Rate Student", only when connected
              PopupMenuItem(
                key: const ValueKey('profileRateMenuItem'),
                value: 'rate',
                child: ListTile(
                  leading: Icon(
                    Icons.star_outline_rounded,
                    color: AppColors.accent,
                  ),
                  title: const Text('Rate Student'),
                ),
              ),
            // "Check Mutual Match"
            const PopupMenuItem(
              value: 'match',
              child: ListTile(
                leading: Icon(Icons.auto_awesome_outlined),
                title: Text('Check Mutual Match'),
              ),
            ),
            // "Report Student"
            const PopupMenuItem(
              value: 'report',
              child: ListTile(
                leading: Icon(Icons.flag_outlined),
                title: Text('Report Student'),
              ),
            ),
            // "Block Student" or "Unblock Student"
            PopupMenuItem(
              key: const ValueKey('blockMenuItem'),
              value: _prefs.isBlocked(student.id) ? 'unblock' : 'block',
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
  );

  /// Reviews written after sessions.
  Widget _buildReviewsSection() {
    final visible = _ratings.take(5).toList(growable: false);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PageFrame.margin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Heading with the number of reviews
          Text(
            'Session Reviews (${_ratings.length})',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          for (final review in visible)
            // One review
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: AppColors.card(radius: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Stars on the left, date on the right
                  Row(
                    children: [
                      for (var i = 0; i < 5; i++)
                        Icon(
                          i < review.rating
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          color: AppColors.accent,
                          size: 16,
                        ),
                      const Spacer(),
                      // Date
                      Text(
                        '${review.createdAt.toLocal().day.toString().padLeft(2, '0')}/'
                        '${review.createdAt.toLocal().month.toString().padLeft(2, '0')}/'
                        '${review.createdAt.toLocal().year}',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  if (review.comment != null &&
                      review.comment!.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    // Written comment
                    Text(
                      review.comment!,
                      style: TextStyle(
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

  /// One number with a label below, such as "4.5 (2)" and "Rating".
  Widget _buildStatItem(String value, String label) {
    return Column(
      children: [
        // The number
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        // The label
        Text(
          label,
          style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  /// A list of skills with a heading, used for teaching and learning.
  Widget _buildSkillsSection({
    required String title,
    required List<String> skills,
    required Color color,
    bool showAdd = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PageFrame.margin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Heading and, on your own profile, a plus button
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Heading
              Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              if (showAdd)
                // Round plus button that opens Edit Profile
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
            // Text when there are no skills
            Text(
              showAdd
                  ? 'Add your skills to get matches.'
                  : 'No skills listed yet.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: skills.map((skill) {
                // One skill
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
                    style: TextStyle(
                      color: AppColors.textPrimary,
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
