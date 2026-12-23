import 'package:flutter/material.dart';

import '../theme/colors.dart';
import 'help_center.dart';

/// The three steps of a swap, for someone new to the app.
void showHowItWorks(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          // Title, three steps and the buttons below each other
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Icon, title and close button
              Row(
                children: [
                  Icon(
                    Icons.help_outline_rounded,
                    color: AppColors.primary,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    // Title
                    child: Text(
                      'How SkillSwap Works',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  // Close button
                  IconButton(
                    tooltip: 'Close guide',
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: Icon(
                      Icons.close_rounded,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // Line below the title
              Text(
                'Exchange knowledge in 3 simple steps — no money needed:',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 16),
              // Step 1
              _buildGuideStep(
                number: '1',
                title: 'Add your skills',
                description:
                    'Open "My Skills" and list at least one skill you can teach and one skill you want to learn.',
                color: AppColors.accent,
              ),
              const SizedBox(height: 12),
              // Step 2
              _buildGuideStep(
                number: '2',
                title: 'Find a match & send a request',
                description:
                    'Tap "Matches" or any student to see their profile, then tap "Connect".',
                color: AppColors.accent,
              ),
              const SizedBox(height: 12),
              // Step 3
              _buildGuideStep(
                number: '3',
                title: 'Accept, chat, schedule & rate',
                description:
                    'Once a request is accepted, live chat and session scheduling unlock automatically.',
                color: AppColors.accent,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                // "Read FAQs & safety tips" button
                child: TextButton.icon(
                  key: const ValueKey('homeFaqButton'),
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    showHelpCenter(context);
                  },
                  icon: const Icon(Icons.quiz_outlined, size: 18),
                  label: const Text('Read FAQs & safety tips'),
                ),
              ),
              const SizedBox(height: 20),
              // The two buttons at the bottom
              Row(
                children: [
                  Expanded(
                    // "My Skills" button
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        Navigator.pushNamed(context, '/edit-profile');
                      },
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('My Skills'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    // "Find Matches" button
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        Navigator.pushNamed(context, '/match');
                      },
                      icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                      label: const Text('Find Matches'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

Widget _buildGuideStep({
  required String number,
  required String title,
  required String description,
  required Color color,
}) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // Round number of the step
      Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          shape: BoxShape.circle,
          border: Border.all(color: color),
        ),
        alignment: Alignment.center,
        child: Text(
          number,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Title of the step
            Text(
              title,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 3),
            // Explanation of the step
            Text(
              description,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
