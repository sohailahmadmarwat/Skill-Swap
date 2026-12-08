import 'package:flutter/material.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../theme/colors.dart';
import '../widgets/user_avatar.dart';

// Screen 5: User Profile / Student Detail Screen.
class StudentDetailScreen extends StatefulWidget {
  final bool isMyProfile;

  const StudentDetailScreen({super.key, this.isMyProfile = false});

  @override
  State<StudentDetailScreen> createState() => _StudentDetailScreenState();
}

class _StudentDetailScreenState extends State<StudentDetailScreen> {
  @override
  Widget build(BuildContext context) {
    // Use the signed-in profile for own-profile routes or matching UIDs,
    // ALWAYS display the actively logged-in user dynamically!
    final studentArg = ModalRoute.of(context)?.settings.arguments as Student?;
    final isCurrentUser =
        UserSession.userId != null && studentArg?.id == UserSession.userId;
    final isMe = widget.isMyProfile || studentArg == null || isCurrentUser;
    final student = isMe ? UserSession.currentUser : studentArg;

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

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Top Cover Landscape Graphic with Back and Options Buttons
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Mountain sunset cover header
                Container(
                  height: 180,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    image: const DecorationImage(
                      image: AssetImage('assets/images/cover.jpg'),
                      fit: BoxFit.cover,
                    ),
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        AppColors.background.withValues(alpha: 0.9),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                  child: Stack(
                    children: [
                      // Subtle decorative mountain icon
                      Positioned(
                        right: 20,
                        bottom: 10,
                        child: Icon(
                          Icons.landscape_rounded,
                          size: 110,
                          color: Colors.white.withValues(alpha: 0.05),
                        ),
                      ),
                      // Top navigation bar icons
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
                                  color: Colors.black.withValues(alpha: 0.35),
                                  shape: BoxShape.circle,
                                ),
                                child: IconButton(
                                  icon: const Icon(
                                    Icons.arrow_back,
                                    color: Colors.white,
                                  ),
                                  onPressed: () => Navigator.pop(context),
                                ),
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  shape: BoxShape.circle,
                                ),
                                child: IconButton(
                                  icon: const Icon(
                                    Icons.more_vert,
                                    color: Colors.white,
                                  ),
                                  onPressed: () {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Profile options'),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Center Glowing Avatar (half-overlapping cover)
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

            // Bio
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

            // Stats Counter Row: 5 Skills to Teach | 3 to Learn | 4.8 Rating
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: AppColors.glassBoxDecoration(radius: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildStatItem('${teachList.length}', 'Skills to Teach'),
                    Container(
                      height: 30,
                      width: 1,
                      color: AppColors.cardBorder,
                    ),
                    _buildStatItem('${learnList.length}', 'Skills to Learn'),
                    Container(
                      height: 30,
                      width: 1,
                      color: AppColors.cardBorder,
                    ),
                    _buildStatItem('${student.rating}', 'Rating'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),

            // Skills I Can Teach Section
            _buildSkillsSection(
              title: 'Skills I Can Teach',
              skills: teachList,
              color: AppColors.primary,
              showAdd: true,
            ),
            const SizedBox(height: 18),

            // Skills I Want to Learn Section
            _buildSkillsSection(
              title: 'Skills I Want to Learn',
              skills: learnList,
              color: AppColors.accentPink,
              showAdd: false,
            ),
            const SizedBox(height: 18),

            const SizedBox(height: 24),

            // Action Buttons: Edit Profile for currentUser, otherwise Send Request.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: isMe
                  ? Container(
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
                          await Navigator.pushNamed(context, '/edit-profile');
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
                          'Edit Profile',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    )
                  : SizedBox(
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
                          onPressed: () => Navigator.pushNamed(
                            context,
                            '/request',
                            arguments: student,
                          ),
                          child: const Text(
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
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  // Stat item column (e.g. 5 | Skills to Teach)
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

  // Skills section with chips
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
                GestureDetector(
                  onTap: () {
                    Navigator.pushNamed(context, '/edit-profile');
                  },
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.add, color: color, size: 16),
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
