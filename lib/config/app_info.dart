/// Public contact address shown in Help, the privacy policy and the terms.
/// Override per build: --dart-define=SUPPORT_EMAIL=help@your-domain
const supportEmail = String.fromEnvironment(
  'SUPPORT_EMAIL',
  defaultValue: 'support@skillswap.edu',
);
