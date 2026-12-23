# SkillSwap

A semester Flutter project: a peer-to-peer student skill-exchange app with a light and a dark theme. Students teach one skill and learn another without money changing hands.

**Presenting the project? Start with [Viva: run it locally and change it live](#viva-run-it-locally-and-change-it-live).**

## Viva: run it locally and change it live

### Before the viva (do this once, at home)

1. Install [Flutter](https://docs.flutter.dev/get-started/install) (this project was tested with 3.32.7), Google Chrome and VS Code with the Flutter extension.
2. Open a terminal in the project folder and check the setup:

   ```bash
   flutter doctor
   flutter pub get
   ```

3. Start the app once with the command below. The first start takes a few minutes; later ones are faster.
4. Prepare **two verified accounts**, with skills that match each other, so you can show requests, chat and calls.

You need internet: sign-in and data use the live Firebase project. Anything you create or delete while presenting is real data, so use your test accounts.

### Start the app

| Where | Command |
|---|---|
| Chrome | `flutter run -d chrome --web-port=5000` |
| Android phone | Turn on USB debugging, connect the cable, tap "Allow", then double-click `run_mobile.bat` |

Keep port 5000 for Chrome. To show two students at once, run one in Chrome and the other on the phone.

`run_local.bat` opens a finished build without hot reload. It is quick for showing the app, but not for changing code: after a change it needs `run_local.bat rebuild`.

### Change something in front of the examiners

1. Leave the app running and open the file from the table below.
2. Change the code and save the file.
3. Click the terminal where the app runs and press `r` (hot reload). The change shows in about a second and you stay on the same page.
4. If nothing changes, press `R` (hot restart). Stop with `q` and start again only after changing `pubspec.yaml`, adding a file to `assets/`, or changing something in `android/`.

Every screen, helper method and visible widget has a comment that says what it is on the page. To find the code of something you see, press `Ctrl+Shift+F` in VS Code and search for its text, for example `Change password`.

| They ask you to change... | Open | Look for |
|---|---|---|
| Colours of the light or dark theme | `lib/theme/colors.dart` | `AppPalette light` / `AppPalette dark` |
| Font, shape of buttons and text boxes | `lib/theme/app_theme.dart` | the theme of that widget |
| App name on Home | `lib/screens/home_screen.dart` | `_header()` |
| Greeting on Home | `lib/screens/home_screen.dart` | `_greeting` |
| The four shortcuts on Home | `lib/screens/home_screen.dart` | `_quickActions()` |
| Categories | `lib/screens/home_screen.dart` | `_categories` |
| Order of the parts of Home | `lib/screens/home_screen.dart` | `slivers:` |
| Light / Dark button | `lib/widgets/theme_menu_button.dart` | `_choices` |
| Items of the side menu | `lib/widgets/app_drawer.dart` | `_buildDrawerItem(` |
| Tabs at the bottom | `lib/widgets/app_bottom_nav.dart` | `BottomNavigationBarItem` |
| Card of a student | `lib/widgets/student_card.dart` | `build` |
| Connect / Pending / Message button | `lib/widgets/connect_button.dart` | `build` |
| Round profile photo | `lib/widgets/user_avatar.dart` | `build` |
| Chat bubble and ticks | `lib/widgets/chat_bubble.dart`, `lib/widgets/message_ticks.dart` | `MessageBubble`, `MessageStatus` |
| Text box of the chat | `lib/screens/chat_screen.dart` | `_buildInput` |
| Hold to delete a chat | `lib/screens/messages_screen.dart` | `_showChatOptions` |
| Slide to clear a notification | `lib/screens/notifications_screen.dart` | `Dismissible` |
| Change email or password | `lib/screens/settings_screen.dart` | `_ChangeEmailDialog`, `_ChangePasswordDialog` |
| Rules for a valid email or password | `lib/screens/login_screen.dart` | `_validate...` methods |
| Which address opens which screen | `lib/main.dart` | `routes:` |
| Reading and saving data | `lib/services/cloud_firestore_services.dart` | the method the screen calls |

Two rules that prevent most errors: do not write `const` in front of a widget that uses `AppColors` (the colours change with the theme), and use `AppColors.onPrimary` for text on a teal button.

### If something goes wrong

| Problem | What to do |
|---|---|
| Red error text after a change | Undo with `Ctrl+Z`, save, press `r` |
| "Port 5000 is already in use" | Close the other terminal that runs the app |
| Phone not found | Run `flutter devices`; reconnect the cable and tap "Allow" on the phone |
| Strange build errors | `flutter clean`, `flutter pub get`, then start again (takes some minutes) |
| Google sign-in does not work | Use email and password |
| A call does not connect | The network may block it; use a mobile hotspot |

## Screens

**Implemented & Firebase-connected features**

| Screen | File | What works |
|---|---|---|
| Splash | `splash_screen.dart` | Restores verified Firebase Auth sessions at startup and routes unverified accounts to email verification |
| Login / Sign Up | `login_screen.dart` | Email/password authentication, Google Sign-In, cross-platform password reset, and Firebase session handling |
| Email Verification | `email_verification_screen.dart` | Resends verification email with 60s cooldown and blocks protected routes until verified |
| Home | `home_screen.dart` | Time-based greeting, guided skill-setup card for new users, Quick Actions (Matches, Requests, Sessions, My Skills), live search, category filter, light/dark button, notification bell, drawer menu, bottom nav |
| Search | `search_screen.dart` | Live search, category pills, dynamically computed popular skill chips, student list |
| Mutual Matching | `matching_screen.dart` | Live bidirectional mutual-skill matching with direct Send Swap Request CTA (direct chat stays gated behind request acceptance) |
| Profile | `student_detail_screen.dart` | Shows the logged-in user or another student with live session ratings & reviews, adaptive skill headings, Edit Profile or Send Request / Check Mutual Match |
| Edit Profile | `edit_profile_screen.dart` | UID-based profile updates, separate teach/learn skills with 1-tap quick-add suggestions (up to 20 per list), profile photo upload, and circular avatar fallback |
| Send Swap Request | `request_screen.dart` | Mutual-skill dropdown validation and transactional swap request creation |
| My Requests | `swap_requests_screen.dart` | Real-time Incoming / Outgoing swap request tabs, receiver Accept / Decline with Undo, sender Withdraw, and direct links to Chat and Scheduling |
| Messages & Chat | `messages_screen.dart`, `chat_screen.dart` | Request-linked participant-only conversations and real-time idempotent messaging; one tick when sent, two when the other student is online, coloured when read; hold a chat to delete it for yourself |
| Notifications | `notifications_screen.dart` | Requests, replies, sessions, reminders and missed calls; slide a row to clear it (with Undo), or clear all |
| Settings | `settings_screen.dart` | Change the email (confirmed by a link sent to the new address) or the password; both ask for the current password. Google accounts change these at Google |
| Scheduling | `schedule_screen.dart` | Request-linked proposals, accept/decline, cancellation, rescheduling, completed-session badges, session history, and local-time / DST display |
| Session Rating | `rating_screen.dart` | Persisted 1–5 star ratings and optional feedback stored in `sessionRatings/{sessionId}_{reviewerUid}` for completed accepted sessions |
| Account & Privacy | `account_screen.dart`, `legal_screen.dart` | Privacy policy, terms, blocked students, and permanent account deletion with re-authentication |

**Supporting components:** `AppDrawer` (`app_drawer.dart`) and `VerifiedUserGate` (`verified_user_gate.dart`).

## Project structure

```text
lib/
  main.dart                 app, theme, named routes, verified-user gate, global background
  theme/colors.dart         light and dark colours, theme choice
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
- **Profile photo:** selected images are uploaded to Cloudinary and their link is saved in the public profile. Photos saved earlier at `profile_photos/{uid}/avatar` in Cloud Storage still load.
- **Avatar fallback:** local assets and authenticated Storage paths are clipped cleanly into circles; missing or failed images fall back to the student's first initial.
- **Scheduling:** sessions require an accepted swap request; proposals use stable operation IDs for safe retries, are stored as UTC instants, and display in each participant's local time zone. Nonexistent daylight-saving times are rejected, and repeated times require choosing an occurrence.
- **Ratings & Reviews:** after an accepted session's scheduled end time passes, each participant can submit one immutable 1–5 star rating and optional comment to `sessionRatings/{sessionId}_{reviewerUid}`. Rules enforce participant membership, accepted status, completed end time, and immutability; private `users/{uid}` aggregates remain client-immutable.
- **Blocking:** block lists are stored at `users/{uid}/blockedUsers/{targetUid}`. Security rules stop new requests, accepts, messages and session proposals when either student has blocked the other.
- **Chat attachments:** photos, videos (MP4, MOV, WebM or 3GP up to 100 MB, or a 30-second recording), voice messages (up to 3 minutes) and Word, PDF, PowerPoint, Excel or text files up to 10 MB, stored in Cloudinary under `chat_media/{requestId}/{senderUid}/{messageId}`. The message is readable only by the two students, but anyone who has a file's link can open it, and the app cannot delete files from Cloudinary.
- **Calls:** voice and video over WebRTC, device to device. Firestore `calls/{callId}` only sets up the connection, and its details are erased when the call ends. In a video call, the screen can be shared from a computer browser or an Android phone.
- **Session reminders:** 1 day and 15 minutes before an accepted session. Android sets its own alarms, so they appear with the app closed; elsewhere the app must be open. They can be switched off in Account & Privacy.
- **Notifications:** opt-in per device. The free Cloudflare Worker in `push/` sends them through Firebase Cloud Messaging while the app is closed, after checking each event in Firestore. While the app is open everything appears live without it. Message previews are hidden on a locked screen when the phone is set to hide sensitive content.
- **Incoming calls:** the phone's ringtone and vibration, Accept and Decline, 30 seconds. On Android the call also covers the lock screen when the app is closed. A missed call leaves a notification and a chat entry with "Call back".
- **Deleting a chat:** hides the messages up to that moment for one student, on all their devices; the time is saved at `users/{uid}.clearedChats`. The other student keeps their copy, and a new message brings the chat back. Cleared notifications are saved in the same private record.
- **One request per pair:** `requestPairs/{uidA_uidB}` holds the open request between two students, and the rules refuse a second one in either direction until it is declined or cancelled.
- **Account deletion:** after re-authentication the app removes photos, the public profile, the private record, the block list and the sign-in, and closes pending requests and upcoming sessions. Shared history (messages, answered requests, past sessions, ratings) is kept without a profile.
- **Routes:** `/`, `/login`, `/verify-email`, `/home`, `/search`, `/student-detail`, `/my-profile`, `/match`, `/chat`, `/request`, `/swap-requests`, `/schedule`, `/messages`, `/notifications`, `/favorites`, `/rating`, `/edit-profile`, `/add-skill`, `/admin`, `/account`, `/settings`, `/privacy`, `/terms`.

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

**Two-user browser test** (two signed-in Chrome sessions: request, accept, chat, files, voice message and video call):

```bash
npm ci --prefix tool/e2e
flutter build web --dart-define=USE_FIREBASE_EMULATORS=true -o build/web-e2e
npx firebase-tools emulators:exec --project demo-skillswap --only auth,firestore,storage "node tool/e2e/two_users.mjs"
```

Set `E2E_SKIP_FILES=1` to leave out files and voice messages, for emulator versions that refuse uploads.

**Release builds:**

```bash
flutter clean      # an old cache can leave out newly added plugins
flutter pub get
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
5. Files use Cloudinary: cloud name and **unsigned** upload preset are in `lib/services/cloudinary.dart`, or build with `--dart-define=CLOUDINARY_CLOUD_NAME=... --dart-define=CLOUDINARY_UPLOAD_PRESET=...`. To open PDFs, allow PDF and ZIP delivery in Cloudinary's security settings. Firebase Storage is used only by the emulator test. Before a public release, sign uploads on a server.
6. For Android store releases, create an upload keystore, copy `android/key.properties.example` to `android/key.properties` and fill it in. Without it, release builds are signed with the debug key and stores reject them.
7. Choose a permanent application ID (Google Play rejects `com.example.*`). Register it in Firebase, download the new `google-services.json`, then change `applicationId` in `android/app/build.gradle.kts`. Google Play also limits `USE_EXACT_ALARM` (used by session reminders) to alarm and calendar apps; remove it there if refused, and reminders may arrive some minutes late.
8. Set a support address that you control in `lib/config/app_info.dart` and in `web/privacy.html`, `web/terms.html` and `web/delete-account.html`.
9. Deploy the web app with `flutter clean`, `flutter pub get`, `flutter build web --release` and then `firebase deploy --only hosting`. The store listing can link to `/privacy` and `/delete-account`.

**Notifications while the app is closed (free, no card):**

1. Firebase Console > Project settings > Service accounts > Generate new private key. Keep this file private, outside the project folder.
2. In `push/`: `npx wrangler login` (creates or opens a free Cloudflare account), then `npx wrangler deploy`. It prints the address of the Worker.
3. `npx wrangler secret put FIREBASE_SERVICE_ACCOUNT < path/to/key.json`, then delete the key file.
4. Put the address in `web/push.json`, build the website and deploy hosting. Installed apps pick it up by themselves.

- Web also needs a Web Push key: Firebase Console > Project settings > Cloud Messaging, then build with `--dart-define=FCM_VAPID_KEY=...`.
- iOS needs an APNs key uploaded to Firebase and the Push Notifications capability added in Xcode.

**Calls:** some school and mobile networks block direct connections. For those, rent or run a TURN server and build with `--dart-define=TURN_URL=turn:host:3478 --dart-define=TURN_USERNAME=... --dart-define=TURN_CREDENTIAL=...`. These values can be extracted from the app, so use a limited account.

**Photos on the web app:** allow the site to read the bucket once with `gcloud storage buckets update gs://skill-swap-89bf0.firebasestorage.app --cors-file=storage.cors.json`. Add your own domain to the file if you use one.

**First storage rules deploy:** the Firebase CLI asks to let Storage rules read Firestore. Answer yes; chat files depend on it.

Deploy `firestore.rules` and `storage.rules` before releasing an app build: blocking, withdrawing a request and account deletion depend on the new rules.

## Notes

- Images other than the student photos were AI-generated. Replace the files in `assets/images/` (keeping the names) to use the original Figma artwork.
- Favourites, recent searches and saved filters are stored on the device per account.
- Facebook sign-in remains disabled until its external provider configuration is available.
