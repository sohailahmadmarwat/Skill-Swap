import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../services/cloud_firestore_services.dart';
import '../services/firebase_auth_service.dart';
import '../services/firebase_storage_service.dart';
import '../theme/colors.dart';
import '../utils/skill_names.dart';
import '../widgets/profile_cover.dart';
import '../widgets/user_avatar.dart';
import '../widgets/tap_area.dart';
import '../widgets/page_frame.dart';

// Screen 12: Edit Profile Screen (5 of 5 Fully Functional Screens)
// Demonstrates: StatefulWidget, setState, TextEditingController, Form validation,
// UserAvatar with live first-letter updates as name is typed, Row, Column,
// Container, Buttons, Icons, and Navigation.pop with result.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, this.firestoreService, this.authService});

  final CloudFirestoreService? firestoreService;
  final FirebaseAuthService? authService;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _deptController;
  late final TextEditingController _bioController;
  final TextEditingController _teachSkillController = TextEditingController();
  final TextEditingController _learnSkillController = TextEditingController();

  late List<String> _teachSkills;
  late List<String> _learnSkills;
  late String _currentName;
  String? _photoPath;
  String? _coverPhotoPath;
  bool _isSaving = false;
  bool _isUploadingPhoto = false;
  bool _isUploadingCover = false;

  @override
  void initState() {
    super.initState();
    final user = UserSession.currentUser;
    _nameController = TextEditingController(text: user.name);
    _deptController = TextEditingController(text: user.department);
    _bioController = TextEditingController(text: user.bio);
    _teachSkills = List.from(
      user.teachSkills.isNotEmpty
          ? user.teachSkills
          : user.teaches.isNotEmpty
          ? [user.teaches]
          : const <String>[],
    );
    _learnSkills = List.from(
      user.learnSkills.isNotEmpty
          ? user.learnSkills
          : user.wants.isNotEmpty
          ? [user.wants]
          : const <String>[],
    );
    _currentName = user.name;
    _photoPath = user.image;
    _coverPhotoPath = user.coverPhoto;

    _nameController.addListener(() {
      setState(() {
        _currentName = _nameController.text;
      });
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _deptController.dispose();
    _bioController.dispose();
    _teachSkillController.dispose();
    _learnSkillController.dispose();
    super.dispose();
  }

  static const int _maxSkillsPerList = 20;
  static const List<String> _suggestedSkills = [
    'Flutter',
    'Python',
    'JavaScript',
    'UI/UX Design',
    'Figma',
    'Data Science',
    'English Speaking',
    'Guitar',
  ];

  bool _addSkillValue(
    List<String> skills,
    String raw, {
    bool ignoreDuplicate = false,
  }) {
    if (raw.trim().isEmpty) return true;
    if (skills.length >= _maxSkillsPerList) {
      _showMessage('You can list up to $_maxSkillsPerList skills per section.');
      return false;
    }
    late final String skill;
    try {
      skill = cleanSkillName(raw);
    } on FormatException catch (error) {
      _showMessage(error.message.toString());
      return false;
    }
    final key = skillNameKey(skill);
    final exists = skills.any((existing) {
      try {
        return skillNameKey(existing) == key;
      } on FormatException {
        return false;
      }
    });
    if (exists) {
      if (!ignoreDuplicate) {
        _showMessage('"$skill" is already in this list.');
      }
      return ignoreDuplicate;
    }
    setState(() {
      skills.add(skill);
    });
    return true;
  }

  void _addSkill(List<String> skills, TextEditingController controller) {
    final added = _addSkillValue(skills, controller.text);
    if (added && controller.text.trim().isNotEmpty) {
      controller.clear();
    }
  }

  void _removeSkill(List<String> skills, String skill) {
    setState(() {
      skills.remove(skill);
    });
  }

  Future<void> _changePhoto() async {
    if (_isSaving || _isUploadingPhoto) return;
    if (!FirebaseStorageService.supportsCurrentPlatform) {
      _showMessage('Profile photo uploads are not supported on this platform.');
      return;
    }
    final uid = UserSession.userId;
    if (uid == null) {
      _showMessage('Please sign in before changing your profile photo.');
      return;
    }

    setState(() => _isUploadingPhoto = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (file == null) return;

      final photoPath = await FirebaseStorageService().uploadProfilePhoto(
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
        image: photoPath,
        coverPhoto: _coverPhotoPath ?? currentUser.coverPhoto,
      );
      await CloudFirestoreService().updateUserProfile(uid, updatedStudent);
      UserSession.updateProfile(updatedStudent);
      if (!mounted) return;
      setState(() => _photoPath = photoPath);
      _showMessage('Profile photo updated.');
    } on FirebaseException catch (error) {
      _showMessage(
        error.message ?? 'Could not upload profile photo (${error.code}).',
      );
    } on PlatformException catch (error) {
      _showMessage(error.message ?? 'Could not open the photo picker.');
    } on FormatException catch (error) {
      _showMessage(error.message.toString());
    } on StateError catch (error) {
      _showMessage(error.message.toString());
    } on UnsupportedError catch (error) {
      _showMessage(error.message ?? 'Profile photo upload is unsupported.');
    } finally {
      if (mounted) setState(() => _isUploadingPhoto = false);
    }
  }

  Future<void> _changeCoverPhoto() async {
    if (_isSaving || _isUploadingPhoto || _isUploadingCover) return;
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
        image: _photoPath ?? currentUser.image,
        coverPhoto: coverPath,
      );
      await CloudFirestoreService().updateUserProfile(uid, updatedStudent);
      UserSession.updateProfile(updatedStudent);
      if (!mounted) return;
      setState(() => _coverPhotoPath = coverPath);
      _showMessage('Cover photo updated.');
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

  Student _profileFromForm(String uid, Student currentUser) {
    return Student(
      id: uid,
      name: _nameController.text.trim(),
      department: _deptController.text.trim().isEmpty
          ? 'CS - 2nd Year'
          : _deptController.text.trim(),
      teaches: _teachSkills.isNotEmpty ? _teachSkills.first : '',
      wants: _learnSkills.isNotEmpty ? _learnSkills.first : '',
      rating: currentUser.rating,
      reviews: currentUser.reviews,
      bio: _bioController.text.trim(),
      teachSkills: cleanSkillNames(_teachSkills),
      learnSkills: cleanSkillNames(_learnSkills),
      teachSkillKeys: skillNameKeys(_teachSkills),
      learnSkillKeys: skillNameKeys(_learnSkills),
      image: _photoPath,
      coverPhoto: _coverPhotoPath,
    );
  }

  Future<void> _saveChanges() async {
    if (_isSaving || _isUploadingPhoto || _isUploadingCover) return;
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your full name')),
      );
      return;
    }

    // Automatically include any skill the user typed into the boxes before
    // tapping Save Changes so first-time users never lose typed skills.
    if (_teachSkillController.text.trim().isNotEmpty) {
      final ok = _addSkillValue(
        _teachSkills,
        _teachSkillController.text,
        ignoreDuplicate: true,
      );
      if (!ok) return;
      _teachSkillController.clear();
    }
    if (_learnSkillController.text.trim().isNotEmpty) {
      final ok = _addSkillValue(
        _learnSkills,
        _learnSkillController.text,
        ignoreDuplicate: true,
      );
      if (!ok) return;
      _learnSkillController.clear();
    }

    final uid = UserSession.userId;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please sign in before saving your profile.'),
        ),
      );
      return;
    }

    final currentUser = UserSession.currentUser;
    late final Student updatedStudent;
    try {
      updatedStudent = _profileFromForm(uid, currentUser);
    } on FormatException catch (error) {
      _showMessage(error.message.toString());
      return;
    }

    setState(() => _isSaving = true);
    try {
      final firestore = widget.firestoreService ?? CloudFirestoreService();
      await firestore.updateUserProfile(uid, updatedStudent);
      UserSession.updateProfile(updatedStudent);
      try {
        final auth = widget.authService ?? FirebaseAuthService();
        await auth.updateCurrentUserDisplayName(
          uid: uid,
          name: updatedStudent.name,
        );
      } on FirebaseAuthException catch (error) {
        if (!mounted) return;
        _showMessage(
          'Profile saved, but the account name could not be synchronized '
          '(${error.code}).',
        );
        return;
      } on StateError catch (error) {
        if (!mounted) return;
        _showMessage('Profile saved, but ${error.message}');
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surface,
          content: Text(
            'Profile updated successfully!',
            style: TextStyle(color: AppColors.accent),
          ),
        ),
      );
      Navigator.pop(context, updatedStudent);
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message ?? 'Could not save profile (${error.code}).',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // Input decoration helper
  InputDecoration _inputDecoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: AppColors.textSecondary, fontSize: 13),
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.border, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.primary, width: 1.8),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The whole page
    return Scaffold(
      // Top bar with back arrow and title
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        // Back arrow
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Edit Profile'),
      ),
      // Scrolls, so everything fits on a small phone
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(PageFrame.margin),
        child: Center(
          // Keeps the page readable on a wide screen
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: PageFrame.maxWidth),
            child: Column(
              children: [
                const SizedBox(height: 10),

                // Cover Photo Preview & Change Cover Button
                ProfileCover(
                  coverPhoto: _coverPhotoPath,
                  height: 120,
                  borderRadius: BorderRadius.circular(18),
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      // "Change Cover" button
                      child: InkWell(
                        key: const ValueKey('editProfileChangeCoverButton'),
                        onTap: _isUploadingCover ? null : _changeCoverPhoto,
                        borderRadius: BorderRadius.circular(20),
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
                                color: AppColors.accent.withValues(alpha: 0.7),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Spinner while the photo is uploading
                                if (_isUploadingCover)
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
                                    size: 14,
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
                ),
                const SizedBox(height: 16),

                // Profile Picture with live first-letter fallback and "Change Photo" button
                Center(
                  child: Column(
                    children: [
                      UserAvatar(
                        name: _currentName,
                        image: _photoPath,
                        radius: 44,
                      ),
                      const SizedBox(height: 10),
                      // "Change Photo" pill button
                      InkWell(
                        onTap: _isUploadingPhoto ? null : _changePhoto,
                        borderRadius: BorderRadius.circular(20),
                        child: TapArea(
                          // Rounded background of the button
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Spinner while the photo is uploading
                                if (_isUploadingPhoto)
                                  SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppColors.onPrimary,
                                    ),
                                  )
                                else
                                  // Camera icon
                                  Icon(
                                    Icons.camera_alt_outlined,
                                    color: AppColors.onPrimary,
                                    size: 14,
                                  ),
                                const SizedBox(width: 6),
                                // Button text
                                Text(
                                  _isUploadingPhoto
                                      ? 'Uploading...'
                                      : 'Change Photo',
                                  style: TextStyle(
                                    color: AppColors.onPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),

                // Full Name TextField
                TextField(
                  controller: _nameController,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: _inputDecoration('Full Name'),
                ),
                const SizedBox(height: 16),

                // Department / Year TextField
                TextField(
                  controller: _deptController,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: _inputDecoration('Department / Year'),
                ),
                const SizedBox(height: 16),

                // Bio TextField (multiline)
                TextField(
                  controller: _bioController,
                  maxLines: 3,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: _inputDecoration('Bio'),
                ),
                const SizedBox(height: 20),

                // Editor for the skills the student can teach
                _buildSkillEditor(
                  key: const ValueKey('teachSkillEditor'),
                  title: 'Skills I Can Teach',
                  subtitle: 'Add skills you can help others learn.',
                  skills: _teachSkills,
                  controller: _teachSkillController,
                  hint: 'Type a skill (e.g. Flutter)',
                  onAdd: () => _addSkill(_teachSkills, _teachSkillController),
                  onPickSuggestion: (skill) =>
                      _addSkillValue(_teachSkills, skill),
                ),
                const SizedBox(height: 14),
                // Editor for the skills the student wants to learn
                _buildSkillEditor(
                  key: const ValueKey('learnSkillEditor'),
                  title: 'Skills I Want to Learn',
                  subtitle: 'Add skills you want someone to teach you.',
                  skills: _learnSkills,
                  controller: _learnSkillController,
                  hint: 'Type a skill (e.g. UI/UX Design)',
                  onAdd: () => _addSkill(_learnSkills, _learnSkillController),
                  onPickSuggestion: (skill) =>
                      _addSkillValue(_learnSkills, skill),
                  accentColor: AppColors.accent,
                ),
                const SizedBox(height: 28),

                // Save Changes
                Container(
                  width: double.infinity,
                  height: 54,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ElevatedButton(
                    key: const ValueKey('editProfileSaveButton'),
                    style: ElevatedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed:
                        _isSaving || _isUploadingPhoto || _isUploadingCover
                        ? null
                        : _saveChanges,
                    // Spinner while saving, otherwise the button text
                    child: _isSaving
                        ? SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.onPrimary,
                            ),
                          )
                        : Text(
                            'Save Changes',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.onPrimary,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// One skill editor: title, chosen skills, suggestions and an input box. It
  /// is used twice, for teaching and for learning.
  Widget _buildSkillEditor({
    Key? key,
    required String title,
    required String subtitle,
    required List<String> skills,
    required TextEditingController controller,
    required String hint,
    required VoidCallback onAdd,
    required ValueChanged<String> onPickSuggestion,
    Color? accentColor,
  }) {
    final accent = accentColor ?? AppColors.primary;
    final existingKeys = skills.map(skillNameKey).toSet();
    final availableSuggestions = _suggestedSkills
        .where((skill) => !existingKeys.contains(skillNameKey(skill)))
        .take(5)
        .toList(growable: false);

    // Card around the editor
    return Container(
      key: key,
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: AppColors.card(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Title and how many skills are used, for example 3/20
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Title
              Text(
                title,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              // Counter
              Text(
                '${skills.length}/$_maxSkillsPerList',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // Short explanation
          Text(
            subtitle,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          if (skills.isEmpty)
            // Hint while the list is empty
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Tap any suggestion below or type your own skill.',
                style: TextStyle(color: AppColors.accent, fontSize: 12.5),
              ),
            ),
          // The chosen skills, each with a remove button
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: skills.map((skill) {
              // Not a Chip: its remove button cannot be 48 by 48.
              return Container(
                padding: const EdgeInsets.only(left: 14),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.25),
                  border: Border.all(color: accent.withValues(alpha: 0.55)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      // Name of the skill
                      child: Text(
                        skill,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    // "x" button that removes the skill
                    IconButton(
                      tooltip: 'Remove $skill',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: () => _removeSkill(skills, skill),
                      icon: Icon(
                        Icons.close,
                        size: 16,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          if (availableSuggestions.isNotEmpty) ...[
            const SizedBox(height: 12),
            // Suggestions heading
            Text(
              'Tap to quick-add:',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            // Suggested skills; one tap adds a skill
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: availableSuggestions
                  .map(
                    // One suggestion
                    (skill) => ActionChip(
                      backgroundColor: AppColors.surface,
                      side: BorderSide(color: accent.withValues(alpha: 0.45)),
                      label: Text(
                        '+ $skill',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12.5,
                        ),
                      ),
                      onPressed: () => onPickSuggestion(skill),
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
          const SizedBox(height: 14),
          // Input row: type a skill, then Add
          Row(
            children: [
              Expanded(
                // Text box for a skill of your own
                child: TextField(
                  controller: controller,
                  textInputAction: TextInputAction.done,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                    filled: true,
                    fillColor: AppColors.surface,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: AppColors.border),
                    ),
                  ),
                  onSubmitted: (_) => onAdd(),
                ),
              ),
              const SizedBox(width: 8),
              // "Add" button
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  // White on teal; on gold, the colour that contrasts with it.
                  foregroundColor: accent == AppColors.accent
                      ? AppColors.background
                      : AppColors.onPrimary,
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
