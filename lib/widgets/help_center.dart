import 'package:flutter/material.dart';

import '../config/app_info.dart';
import '../theme/colors.dart';

/// Frequently asked questions shown in Help & Support.
const helpFaqs = <({String question, String answer})>[
  (
    question: 'How do I find someone to swap skills with?',
    answer:
        'Add at least one skill you can teach and one you want to learn in '
        'Edit Profile & Skills. Then open Matches or Search and tap Send '
        'Request on a student card.',
  ),
  (
    question: 'How do I know if my request was accepted?',
    answer:
        'Open My Requests → Outgoing. Each request shows a status: Pending '
        '(waiting), Accepted (chat and scheduling are unlocked) or Declined.',
  ),
  (
    question: 'I declined a request by mistake. Can I undo it?',
    answer:
        'Yes — tap Undo on the message that appears right after you decline. '
        'You have 5 seconds before the decline is sent.',
  ),
  (
    question: 'How do I call my swap partner?',
    answer:
        'Open your chat and tap the phone icon, then choose Video or Voice. '
        'Both of you need SkillSwap open, or notifications turned on to hear '
        'about the call. In a video call, tap Share screen to show your '
        'screen. Calls are not recorded.',
  ),
  (
    question: 'What can I send in a chat?',
    answer:
        'Tap + for photos, videos (up to 100 MB) and documents (Word, PDF, PowerPoint, Excel or text, '
        'up to 10 MB). Tap the microphone to record a voice message, then '
        'Send or Cancel.',
  ),
  (
    question: 'How do I turn notifications on or off?',
    answer:
        'Open the menu → Account & Privacy → Notify me on this device. '
        'Session reminders have their own switch there.',
  ),
  (
    question: 'Can I take back a request I sent?',
    answer:
        'Yes, until it is answered. Tap Pending on the student, or open '
        'Requests → Outgoing, and choose Cancel request.',
  ),
  (
    question: 'How do I delete my account?',
    answer:
        'Open the menu → Account & Privacy → Delete account. This is '
        'permanent.',
  ),
  (
    question: 'How do I schedule or rebook a session?',
    answer:
        'Open Sessions (or the calendar icon in a chat) and tap Propose a '
        'session. For a past session, open it and tap Book again to reuse '
        'the same day, time and length next week.',
  ),
  (
    question: 'Why can\'t I pick a certain time?',
    answer:
        'SkillSwap stops you from double booking. If the time overlaps '
        'another pending or accepted session, choose a different time or a '
        'shorter length.',
  ),
  (
    question: 'How do I cancel a session?',
    answer:
        'Open the session in Sessions and tap Cancel session. You will be '
        'asked to confirm first, so nothing is cancelled by accident.',
  ),
  (
    question: 'Someone is bothering me. What can I do?',
    answer:
        'Open their profile (or the ⋮ menu in your chat) and tap Report or '
        'Block. Blocking hides them and stops requests, messages and session '
        'proposals between you. Reports are reviewed privately by an admin.',
  ),
];

/// Help & Support: quick-start steps, FAQs and safety options.
Future<void> showHelpCenter(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, controller) => SafeArea(
        child: ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Row(
              children: [
                const Icon(
                  Icons.help_outline_rounded,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Help & Support',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close help',
                  onPressed: () => Navigator.pop(sheetContext),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Getting started',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              '1. Add what you can teach and want to learn in "Edit Profile & Skills".\n'
              '2. Open "Matches" or "Search" and tap Connect.\n'
              '3. After a request is accepted, chat, schedule and rate your session.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Frequently asked questions',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.bold,
              ),
            ),
            for (final faq in helpFaqs)
              Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  minTileHeight: 48,
                  iconColor: AppColors.accent,
                  collapsedIconColor: AppColors.textSecondary,
                  title: Text(
                    faq.question,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  childrenPadding: const EdgeInsets.only(bottom: 12),
                  expandedAlignment: Alignment.centerLeft,
                  children: [
                    Text(
                      faq.answer,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: AppColors.card(radius: 14),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    color: AppColors.primary,
                    semanticLabel: 'Safety',
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Stay safe: use Report or Block from any student\'s '
                      'profile or chat menu (⋮). Still stuck? Email '
                      '$supportEmail.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        height: 1.45,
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
  );
}
