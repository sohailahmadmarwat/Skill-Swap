import 'package:flutter/material.dart';

import '../models/student.dart';
import '../services/app_activity.dart';
import '../theme/colors.dart';
import '../utils/student_search.dart';
import 'connect_button.dart';
import 'user_avatar.dart';

/// One student in a list: who they are, what they teach and want, and the
/// button that fits where the two of you stand.
class StudentCard extends StatelessWidget {
  const StudentCard({
    super.key,
    required this.student,
    this.isFavorite = false,
    this.onFavoriteToggle,
    this.onOpen,
  });

  final Student student;
  final bool isFavorite;
  final VoidCallback? onFavoriteToggle;

  /// Runs before leaving the screen, for example to remember a search.
  final VoidCallback? onOpen;

  Widget _skills(String label, List<String> skills) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      '$label: ${skills.isEmpty ? 'not added yet' : skills.join(', ')}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
    ),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DecoratedBox(
      decoration: AppColors.card(),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppColors.cardRadius),
          onTap: () {
            onOpen?.call();
            Navigator.pushNamed(context, '/student-detail', arguments: student);
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(
                      name: student.name,
                      image: student.image,
                      radius: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            student.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            student.department,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onFavoriteToggle != null)
                      IconButton(
                        tooltip: isFavorite
                            ? 'Remove from favorites'
                            : 'Save to favorites',
                        onPressed: onFavoriteToggle,
                        icon: Icon(
                          isFavorite ? Icons.favorite : Icons.favorite_border,
                          color: isFavorite
                              ? AppColors.accent
                              : AppColors.textSecondary,
                          size: 20,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                _skills('Teaches', teachingSkills(student)),
                _skills('Wants to learn', learningSkills(student)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.star_rounded,
                      color: AppColors.accent,
                      size: 18,
                      semanticLabel: 'Rating',
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ListenableBuilder(
                        listenable: AppActivity.instance,
                        builder: (context, _) {
                          final summary = AppActivity.instance.ratingSummaryFor(
                            student.id,
                          );
                          final label = summary.count > 0
                              ? '${summary.formattedAverage} (${summary.count})'
                              : student.reviews > 0
                              ? '${student.ratingLabel} (${student.reviews})'
                              : student.ratingLabel;
                          return Text(
                            label,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          );
                        },
                      ),
                    ),
                    ConnectButton(
                      key: ValueKey('connect-${student.id}'),
                      student: student,
                      onOpen: onOpen,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
