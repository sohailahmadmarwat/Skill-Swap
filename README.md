# SkillSwap

A semester Flutter project: a peer-to-peer student skill-exchange app with a dark neon / glassmorphism UI. Students teach one skill and learn another without money changing hands.

## Screens (15)

**Implemented & Firebase-connected features**

| Screen | File | What works |
|---|---|---|
| Splash | `splash_screen.dart` | Restores verified Firebase Auth sessions at startup and routes unverified accounts to email verification |
| Login / Sign Up | `login_screen.dart` | Email/password authentication, Google Sign-In, cross-platform password reset, and Firebase session handling |
| Email Verification | `email_verification_screen.dart` | Resends verification email with 60s cooldown and blocks protected routes until verified |
| Home | `home_screen.dart` | Time-based greeting, guided skill-setup card for new users, Quick Actions (Matches, Requests, Sessions, My Skills), live search, category filter, drawer menu, bottom nav |
| Search | `search_screen.dart` | Live search, category pills, dynamically computed popular skill chips, student list |
| Mutual Matching | `matching_screen.dart` | Live bidirectional mutual-skill matching with direct Send Swap Request CTA (direct chat stays gated behind request acceptance) |
| Profile | `student_detail_screen.dart` | Shows the logged-in user or another student with live session ratings & reviews, adaptive skill headings, Edit Profile or Send Request / Check Mutual Match |
| Edit Profile | `edit_profile_screen.dart` | UID-based profile updates, separate teach/learn skills with 1-tap quick-add suggestions (up to 20 per list), profile photo upload, and circular avatar fallback |
| Send Swap Request | `request_screen.dart` | Mutual-skill dropdown validation and transactional swap request creation |
| My Requests | `swap_requests_screen.dart` | Real-time Incoming / Outgoing swap request tabs, receiver Accept / Reject, and direct links to Chat and Scheduling |
| Messages & Chat | `messages_screen.dart`, `chat_screen.dart` | Request-linked participant-only conversations and real-time idempotent messaging |
| Scheduling | `schedule_screen.dart` | Request-linked proposals, accept/decline, cancellation, rescheduling, completed-session badges, session history, and local-time / DST display |
| Session Rating | `rating_screen.dart` | Persisted 1–5 star ratings and optional feedback stored in `sessionRatings/{sessionId}_{reviewerUid}` for completed accepted sessions |

**Supporting components:** `AppDrawer` (`app_drawer.dart`) and `VerifiedUserGate` (`verified_user_gate.dart`).

## Project structure

```text
lib/
  main.dart                 app, theme, named routes, verified-user gate, global background
  theme/colors.dart         colours, gradients, glass card decoration
  models/
    student.dart            Student model (Set, Map, Record helpers)
    user_session.dart       the currently logged-in user
    swap_request.dart       swap request model
    conversation.dart       request-linked chat conversation model
    message.dart            chat message model
    scheduled_session.dart  request-linked learning sessions
    session_rating.dart     post-session rating & summary models
  services/
    firebase_auth_service.dart
    cloud_firestore_services.dart
    firebase_storage_service.dart
  utils/
    local_time_resolution.dart local-time to UTC and DST resolution
    skill_names.dart           canonical skill label & key normalization
  widgets/
    user_avatar.dart        circular avatar with Storage & first-letter fallback
    student_card.dart       reusable student card
    app_drawer.dart         side drawer
    verified_user_gate.dart email-verification route guard
  screens/                  one file per screen
assets/images/              logo, backgrounds, illustrations, student photos
```

## Key behaviour

- **Logged-in user:** `UserSession.currentUser` is set at login and used by the greeting, avatar, drawer, profile, match and rating screens.
- **Account and profile:** Email/password and Google sign-in use Firebase Authentication. Private account data is stored at `users/{uid}`; discoverable student details are stored separately at `publicProfiles/{uid}` and are readable only by verified signed-in students.
- **Session:** Firebase restores authenticated sessions at startup. Signing out clears Firebase Authentication and the in-memory profile.
- **Profile photo:** selected images are uploaded to `profile_photos/{uid}/avatar` in Cloud Storage; the object path is saved in the public profile and loaded through authenticated Storage access.
- **Avatar fallback:** local assets and authenticated Storage paths are clipped cleanly into circles; missing or failed images fall back to the student's first initial.
- **Scheduling:** sessions require an accepted swap request; proposals use stable operation IDs for safe retries, are stored as UTC instants, and display in each participant's local time zone. Nonexistent daylight-saving times are rejected, and repeated times require choosing an occurrence.
- **Ratings & Reviews:** after an accepted session's scheduled end time passes, each participant can submit one immutable 1–5 star rating and optional comment to `sessionRatings/{sessionId}_{reviewerUid}`. Rules enforce participant membership, accepted status, completed end time, and immutability; private `users/{uid}` aggregates remain client-immutable.
- **Routes:** `/`, `/login`, `/verify-email`, `/home`, `/search`, `/student-detail`, `/my-profile`, `/match`, `/chat`, `/request`, `/swap-requests`, `/schedule`, `/messages`, `/rating`, `/edit-profile`, `/add-skill`.

## Run & verify locally

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
flutter run -d chrome --web-port=5000   # browser
```

**Firebase Emulator security rules suite:**

```bash
npx firebase-tools emulators:exec --project demo-skillswap --only auth,firestore,storage "node tool/firebase_emulator_tests.mjs"
```

**Release builds:**

```bash
flutter build web --release
flutter build apk --release
```

**On an Android phone:** enable USB debugging, connect by cable, tap "Allow", then double-click `run_mobile.bat` (debug mode: `r` hot reload, `R` hot restart, `q` quit).

After adding new files to `assets/`, stop and run the app again; hot restart does not pick up new assets.

## Firebase setup

The app's Firebase project configuration is present for `skill-swap-89bf0`. Before deploying or testing on live Firebase:

1. In Firebase Console, enable **Email/Password** and **Google** under Authentication > Sign-in method. Configure the OAuth consent screen and authorized domains for web sign-in.
2. For Android Google sign-in, register the Android app's SHA-1 and SHA-256 signing certificate fingerprints in Firebase project settings and keep the updated `google-services.json` at `android/app/google-services.json`.
3. For iOS/macOS Google sign-in, register each platform app in Firebase and add its generated reversed client ID as a URL scheme in the platform configuration.
4. Create/enable Cloud Firestore and deploy the reviewed rules with `firebase deploy --only firestore:rules`.
5. Confirm the Firebase Storage bucket is created (Cloud Storage may require the Blaze plan) and deploy the reviewed rules with `firebase deploy --only storage`.
6. For Android Play Store releases, configure a release signing keystore and unique `applicationId` in `android/app/build.gradle.kts` (currently set to `com.example.skill_swap` with debug signing).

## Notes

- Images other than the student photos were AI-generated. Replace the files in `assets/images/` (keeping the names) to use the original Figma artwork.
- Home card favorites are currently in-memory UI state (session-only) and push notifications remain a future stretch enhancement.
- Facebook sign-in remains disabled until its external provider configuration is available.
