import 'package:flutter/material.dart';

import '../config/app_info.dart';
import '../theme/colors.dart';
import '../widgets/page_frame.dart';

typedef LegalSection = ({String title, String body});

const legalUpdated = '14 December 2026';

// Keep these in step with web/privacy.html and web/terms.html.
const privacySections = <LegalSection>[
  (
    title: 'What we collect',
    body:
        'Your name, email address and department or year; the skills you teach '
        'and want to learn; your bio and photos if you add them; your swap '
        'requests, messages, sessions, ratings and reports; the photos, voice '
        'messages and documents you send in chats; the time and length of '
        'calls; and, if you turn on notifications, a device token.',
  ),
  (
    title: 'How it is used',
    body:
        'To sign you in, show your profile to other verified students, match '
        'skills, and let accepted partners chat, schedule and rate sessions. '
        'SkillSwap does not show ads and does not sell your data.',
  ),
  (
    title: 'Who can see it',
    body:
        'Your profile, photos and the ratings you give and receive are visible '
        'to signed-in students with a verified email. Your email address is '
        'not shown on your profile. Messages and files are visible only to '
        'the two students in the chat. Calls are encrypted between the two '
        'devices and are not recorded; each device can see the network '
        'address of the other during a call. Administrators can see reports, requests, '
        'sessions and ratings to keep the service safe.',
  ),
  (
    title: 'Where it is stored',
    body:
        'Data is stored with Google Firebase, which also delivers '
        'notifications. Photos, videos, voice messages and documents are '
        'stored with Cloudinary, and anyone who has the link to a file can '
        'open it. Recent searches, saved filters and favourites '
        'stay on your device.',
  ),
  (
    title: 'Deleting your data',
    body:
        'Open the menu, then Account & Privacy, then Delete account. This '
        'removes your sign-in, profile, private record and block list, '
        'and closes pending requests and upcoming sessions. Messages, answered '
        'files you sent, requests, past sessions, ratings and reports are kept for the other '
        'student and for safety, without your profile attached. To have the '
        'photos and files themselves erased, contact us.',
  ),
  (title: 'Contact', body: 'Privacy questions or requests: $supportEmail'),
];

const termsSections = <LegalSection>[
  (
    title: 'Using SkillSwap',
    body:
        'SkillSwap helps students exchange skills without payment. Use your '
        'real name, keep your profile accurate and keep your sign-in private.',
  ),
  (
    title: 'Be respectful',
    body:
        'Do not harass, threaten, spam, impersonate others, or post illegal or '
        'inappropriate content. Use Report and Block if someone does.',
  ),
  (
    title: 'Sessions',
    body:
        'Sessions are arranged between students. SkillSwap does not check '
        'qualifications or supervise sessions. Meet in public or online, and '
        'cancel in good time if you cannot attend.',
  ),
  (
    title: 'Moderation',
    body:
        'Administrators may remove profiles or ratings and suspend accounts '
        'that break these terms.',
  ),
  (
    title: 'Ending your use',
    body:
        'You can delete your account at any time in Account & Privacy. The '
        'service is provided as it is and may change or stop.',
  ),
  (title: 'Contact', body: 'Questions about these terms: $supportEmail'),
];

/// Shows the Privacy Policy or the Terms of Use. The text is in the lists
/// above.
class LegalScreen extends StatelessWidget {
  const LegalScreen.privacy({super.key})
    : title = 'Privacy Policy',
      sections = privacySections;

  const LegalScreen.terms({super.key})
    : title = 'Terms of Use',
      sections = termsSections;

  final String title;
  final List<LegalSection> sections;

  @override
  // The whole page
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    // Top bar with the title
    appBar: AppBar(
      title: Text(title),
      // Opened from a web link, there is no earlier screen to go back to.
      leading: Navigator.canPop(context)
          ? null
          : BackButton(
              onPressed: () => Navigator.pushReplacementNamed(context, '/'),
            ),
    ),
    // The sections, one below the other
    body: ListView(
      padding: const EdgeInsets.fromLTRB(
        PageFrame.margin,
        8,
        PageFrame.margin,
        32,
      ),
      children: [
        // Date of the last change
        Text(
          'Last updated $legalUpdated',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        for (final section in sections) ...[
          const SizedBox(height: 20),
          // Section heading
          Semantics(
            header: true,
            child: Text(
              section.title,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 6),
          // Section text; it can be selected and copied
          SelectableText(
            section.body,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14.5,
              height: 1.5,
            ),
          ),
        ],
      ],
    ),
  );
}
