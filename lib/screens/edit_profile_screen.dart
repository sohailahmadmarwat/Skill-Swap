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
import '../widgets/user_avatar.dart';

// Screen 12: Edit Profile Screen (5 of 5 Fully Functional Screens)
// Demonstrates: StatefulWidget, setState, TextEditingController, Form validation,
// UserAvatar with live first-letter updates as name is typed, Row, Column,
// Container, Buttons, Icons, and Navigation.pop with result.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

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
  bool _isSaving = false;
  bool _isUploadingPhoto = false;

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

  void _addSkill(List<String> skills, TextEditingController controller) {
    final raw = controller.text;
    if (raw.trim().isEmpty) return;
    late final String skill;
    try {
      skill = cleanSkillName(raw);
    } on FormatException catch (error) {
      _showMessage(error.message.toString());
      return;
    }
    final key = skillNameKey(skill);
    final exists = skills.any((existing) {
      try {
        return skillNameKey(existing) == key;
      } on FormatException {
        return false;
      }
    });
    if (!exists) {
      setState(() {
        skills.add(skill);
        controller.clear();
      });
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
      final updatedStudent = Student(
        id: uid,
        name: currentUser.name,
        department: currentUser.department,
        teaches: currentUser.teaches,
        wants: currentUser.wants,
        rating: currentUser.rating,
        reviews: currentUser.reviews,
        teachSkills: currentUser.teachSkills,
        learnSkills: currentUser.learnSkills,
        teachSkillKeys: currentUser.teachSkillKeys,
        learnSkillKeys: currentUser.learnSkillKeys,
        bio: currentUser.bio,
        image: photoPath,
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
    );
  }

  Future<void> _saveChanges() async {
    if (_isSaving || _isUploadingPhoto) return;
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your full name')),
      );
      return;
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
      await CloudFirestoreService().updateUserProfile(uid, updatedStudent);
      UserSession.updateProfile(updatedStudent);
      try {
        await FirebaseAuthService().updateCurrentUserDisplayName(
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
        const SnackBar(
          backgroundColor: AppColors.cardBg,
          content: Text(
            'Profile updated successfully!',
            style: TextStyle(color: AppColors.accentCyan),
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
      labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
      filled: true,
      fillColor: const Color(0x80161536),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.cardBorder, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.8),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Edit Profile',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const SizedBox(height: 10),

            // Profile Picture with live first-letter fallback and "Change Photo" button
            Center(
              child: Column(
                children: [
                  UserAvatar(
                    name: _currentName,
                    image: _photoPath,
                    radius: 44,
                    showGlow: true,
                  ),
                  const SizedBox(height: 10),
                  // "Change Photo" pill button
                  InkWell(
                    onTap: _isUploadingPhoto ? null : _changePhoto,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        gradient: AppColors.primaryGradient,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isUploadingPhoto)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          else
                            const Icon(
                              Icons.camera_alt_outlined,
                              color: Colors.white,
                              size: 14,
                            ),
                          const SizedBox(width: 6),
                          Text(
                            _isUploadingPhoto ? 'Uploading...' : 'Change Photo',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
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
              style: const TextStyle(color: Colors.white),
              decoration: _inputDecoration('Full Name'),
            ),
            const SizedBox(height: 16),

            // Department / Year TextField
            TextField(
              controller: _deptController,
              style: const TextStyle(color: Colors.white),
              decoration: _inputDecoration('Department / Year'),
            ),
            const SizedBox(height: 16),

            // Bio TextField (multiline)
            TextField(
              controller: _bioController,
              maxLines: 3,
              style: const TextStyle(color: Colors.white),
              decoration: _inputDecoration('Bio'),
            ),
            const SizedBox(height: 20),

            _buildSkillEditor(
              title: 'Skills I Can Teach',
              skills: _teachSkills,
              controller: _teachSkillController,
              hint: 'Add a teaching skill (e.g. Flutter)...',
              onAdd: () => _addSkill(_teachSkills, _teachSkillController),
            ),
            const SizedBox(height: 14),
            _buildSkillEditor(
              title: 'Skills I Want to Learn',
              skills: _learnSkills,
              controller: _learnSkillController,
              hint: 'Add a learning skill (e.g. UI/UX)...',
              onAdd: () => _addSkill(_learnSkills, _learnSkillController),
              accent: AppColors.accentPink,
            ),
            const SizedBox(height: 28),

            // Save Changes Gradient CTA Button
            Container(
              width: double.infinity,
              height: 52,
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.4),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _isSaving || _isUploadingPhoto ? null : _saveChanges,
                child: _isSaving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Save Changes',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildSkillEditor({
    required String title,
    required List<String> skills,
    required TextEditingController controller,
    required String hint,
    required VoidCallback onAdd,
    Color accent = AppColors.primary,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: AppColors.glassBoxDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          if (skills.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                'Add your skills to get matches.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: skills.map((skill) {
              return Chip(
                backgroundColor: accent.withValues(alpha: 0.25),
                side: BorderSide(color: accent.withValues(alpha: 0.5)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                label: Text(
                  skill,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
                deleteIcon: const Icon(
                  Icons.close,
                  size: 14,
                  color: AppColors.textMuted,
                ),
                onDeleted: () => _removeSkill(skills, skill),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                    filled: true,
                    fillColor: const Color(0xFF131230),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppColors.cardBorder),
                    ),
                  ),
                  onSubmitted: (_) => onAdd(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: Icon(Icons.add_circle, color: accent, size: 28),
                onPressed: onAdd,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
