import 'package:flutter/material.dart';
import '../models/student.dart';
import '../theme/colors.dart';

// Add Skill Swapper Screen (Tasks 5 & 6)
// Demonstrates: StatefulWidget, GlobalKey<FormState>, Form validation with
// TextFormField validators (required, email format, numeric range 1.0 - 5.0),
// TextEditingController, and returning a new Student object via Navigator.pop(context, value).
class AddSkillScreen extends StatefulWidget {
  const AddSkillScreen({super.key});

  @override
  State<AddSkillScreen> createState() => _AddSkillScreenState();
}

class _AddSkillScreenState extends State<AddSkillScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _deptController = TextEditingController();
  final TextEditingController _teachesController = TextEditingController();
  final TextEditingController _wantsController = TextEditingController();
  final TextEditingController _ratingController = TextEditingController(
    text: '4.5',
  );
  final TextEditingController _bioController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _deptController.dispose();
    _teachesController.dispose();
    _wantsController.dispose();
    _ratingController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  void _submitForm() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final teaches = _teachesController.text.trim();
    final wants = _wantsController.text.trim();
    final rating = double.parse(_ratingController.text.trim());
    final bio = _bioController.text.trim();

    final newStudent = Student(
      name: _nameController.text.trim(),
      email: _emailController.text.trim(),
      department: _deptController.text.trim(),
      teaches: teaches,
      wants: wants,
      rating: rating,
      reviews: 1,
      teachSkills: [teaches],
      learnSkills: [wants],
      bio: bio.isEmpty
          ? 'Ready to teach $teaches and learn $wants on SkillSwap!'
          : bio,
      image: null,
    );

    // Task 5: Return new Student object back to the list screen
    Navigator.pop(context, newStudent);
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hintText,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hintText,
      labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
      hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
      prefixIcon: Icon(icon, color: AppColors.accentCyan, size: 20),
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
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.8),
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
          'Add Skill Swapper',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: AppColors.glassBoxDecoration(radius: 16),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.person_add_alt_1_rounded,
                        color: AppColors.accentCyan,
                        size: 26,
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Add a student listing to the SkillSwap directory. All required fields are validated before saving.',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // 1. Required TextFormField: Student Full Name
                TextFormField(
                  controller: _nameController,
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Full Name *',
                    hintText: 'e.g. Bilal Hassan',
                    icon: Icons.person_outline,
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) {
                      return 'Full name is required';
                    }
                    if (text.length < 2) {
                      return 'Name must be at least 2 characters';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // 2. Email Format TextFormField: Student Email
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Student Email *',
                    hintText: 'e.g. bilal@university.edu',
                    icon: Icons.email_outlined,
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) {
                      return 'Student email is required';
                    }
                    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text)) {
                      return 'Enter a valid email address';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // 3. Required TextFormField: Department / Year
                TextFormField(
                  controller: _deptController,
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Department / Year *',
                    hintText: 'e.g. CS - 3rd Year',
                    icon: Icons.school_outlined,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Department is required';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // 4. Required TextFormField: Skill Taught
                TextFormField(
                  controller: _teachesController,
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Skill They Teach *',
                    hintText: 'e.g. Flutter, Python, Figma',
                    icon: Icons.lightbulb_outline,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter a skill they can teach';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // 5. Required TextFormField: Skill Wanted
                TextFormField(
                  controller: _wantsController,
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Skill They Want *',
                    hintText: 'e.g. UI/UX Design, Guitar',
                    icon: Icons.auto_awesome_outlined,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter a skill they want to learn';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // 6. Number Range TextFormField: Initial Rating (1.0 - 5.0)
                TextFormField(
                  controller: _ratingController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Rating (1.0 - 5.0) *',
                    hintText: 'e.g. 4.8',
                    icon: Icons.star_outline_rounded,
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) {
                      return 'Rating is required';
                    }
                    final parsed = double.tryParse(text);
                    if (parsed == null) {
                      return 'Enter a valid number (e.g. 4.5)';
                    }
                    if (parsed < 1.0 || parsed > 5.0) {
                      return 'Rating must be between 1.0 and 5.0';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // Optional Bio
                TextFormField(
                  controller: _bioController,
                  maxLines: 3,
                  style: const TextStyle(color: Colors.white),
                  decoration: _fieldDecoration(
                    label: 'Short Bio (Optional)',
                    hintText: 'Share availability or learning goals...',
                    icon: Icons.notes_rounded,
                  ),
                ),
                const SizedBox(height: 24),

                // Submit Button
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
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _submitForm,
                    icon: const Icon(
                      Icons.check_circle_outline_rounded,
                      color: Colors.white,
                    ),
                    label: const Text(
                      'Add to SkillSwap',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
