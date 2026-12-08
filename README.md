# SkillSwap

A semester Flutter project: a student skill-exchange app with a dark neon / glassmorphism UI. Students teach one skill and learn another.

## Screens (13)

**Implemented features**

| Screen | File | What works |
|---|---|---|
| Login / Sign Up | `login_screen.dart` | Email/password authentication, Google Sign-In, password reset, and Firebase session handling |
| Home | `home_screen.dart` | Time-based greeting for the logged-in user, live search, category filter, favourites, notifications sheet, drawer, bottom nav |
| Search | `search_screen.dart` | Live search, category pills, popular skill chips, student list |
| Profile | `student_detail_screen.dart` | Shows the logged-in user, or another student when opened from a card; Send Request |
| Edit Profile | `edit_profile_screen.dart` | UID-based profile updates, separate teach/learn skills, profile photo upload, and avatar fallback |
| Scheduling | `schedule_screen.dart` | Request-linked proposals, accept/decline, cancellation, rescheduling, session history, and local-time display |

**Other screens:** Splash, Matching ("It's a Match!"), Chat, Send Swap Request, Messages, Rating, and the Navigation Drawer.

## Project structure

```
lib/
  main.dart                 app, theme, named routes, global background
  theme/colors.dart         colours, gradients, glass card decoration
  models/
    student.dart            Student model (Set, Map, Record helpers)
    user_session.dart       the currently logged-in user
    chat_message.dart       message and conversation models
    scheduled_session.dart  request-linked learning sessions
  utils/
    local_time_resolution.dart local-time to UTC and DST resolution
  widgets/
    user_avatar.dart        avatar with first-letter fallback
    student_card.dart       reusable student card
    app_drawer.dart         side drawer
  screens/                  one file per screen
assets/images/              logo, backgrounds, illustrations, student photos
```

## Key behaviour

- **Logged-in user:** `UserSession.currentUser` is set at login and used by the greeting, avatar, drawer, profile, match and rating screens. Nothing is hard-coded to one name.
- **Account and profile:** Email/password and Google sign-in use Firebase Authentication. Private account data is stored at `users/{uid}`; discoverable student details are stored separately at `publicProfiles/{uid}` and are readable only by signed-in students.
- **Session:** Firebase restores authenticated sessions at startup. Signing out clears Firebase Authentication and the in-memory profile.
- **Profile photo:** selected images are uploaded to `profile_photos/{uid}/avatar` in Cloud Storage; the object path is saved in the public profile and loaded through authenticated Storage access.
- **Avatar fallback:** local assets and authenticated Storage paths are supported; missing or failed images fall back to the student's first initial.
- **Scheduling:** sessions require an accepted swap request; proposals use stable operation IDs for safe retries, are stored as UTC instants, and display in each participant's local time zone. Nonexistent daylight-saving times are rejected, and repeated times require choosing an occurrence.
- **Greeting:** "Good morning / afternoon / evening, <first name>" from `DateTime.now().hour`.
- **Routes:** `/`, `/login`, `/home`, `/search`, `/student-detail`, `/my-profile`, `/match`, `/chat`, `/request`, `/schedule`, `/messages`, `/rating`, `/edit-profile`.

## Course topics used

MaterialApp, StatelessWidget / StatefulWidget, setState, Row, Column, SizedBox, Container, buttons, icons, GestureDetector, ListView.builder, TextField, Navigator, ListTile, CircleAvatar, Card, Sets, Maps, Records, functions, conditional operators. No state-management or other external packages.

## Run it

```bash
flutter pub get
flutter run -d chrome --web-port=5000   # browser
```

**On an Android phone:** enable USB debugging, connect by cable, tap "Allow", then double-click `run_mobile.bat` (debug mode: `r` hot reload, `R` hot restart, `q` quit).

After adding new files to `assets/`, stop and run the app again; hot restart does not pick up new assets.

## Firebase setup

The app's Firebase project configuration is already present. Before using authentication and profile features:

1. In Firebase Console, enable **Email/Password** and **Google** under Authentication > Sign-in method. Configure the OAuth consent screen and authorized domains for web sign-in.
2. For Android Google sign-in, register the Android app's SHA-1 and SHA-256 signing certificate fingerprints in Firebase project settings. Download the updated `google-services.json` after enabling Google; it must include the Android OAuth client and web client entry. Keep it at `android/app/google-services.json`.
3. For iOS/macOS Google sign-in, register each platform app in Firebase and add its generated reversed client ID as a URL scheme in the platform configuration. Supply client IDs via the `GOOGLE_SIGN_IN_CLIENT_ID` / `GOOGLE_SIGN_IN_SERVER_CLIENT_ID` build-time defines only if required by the generated configuration.
4. Create/enable the Cloud Firestore database and deploy the included rules with `firebase deploy --only firestore:rules` after reviewing them. The rules authorize request-linked sessions only for the two participants in the accepted request. Signed-in students can read public profiles; only the owner can create, edit, or delete their profile. `/users/{uid}` remains owner-only.
5. Confirm the Firebase Storage bucket is created and available for this project. Cloud Storage may require the Blaze (pay-as-you-go) plan. Deploy the included rules with `firebase deploy --only storage`; signed-in students can read profile photos, but only the owner can upload or delete at `profile_photos/{uid}/avatar`, up to 5 MB.
6. On iOS/macOS, keep the photo-library usage string and file-selection entitlements in place. On Android, the image picker uses the system photo picker. Profile-photo upload is supported on Android, iOS, macOS, and web; Windows/Linux uploads are intentionally disabled.

Existing `users/{uid}` profile documents are migrated transactionally into `publicProfiles/{uid}` when that account next signs in. Only fields successfully copied to the public profile are removed from the private document; `rating` and `reviews` remain private and client-immutable. Publishing or changing those aggregates requires a trusted server/Admin SDK migration; the client does not write them. Valid HTTP(S) photo URLs are preserved. Firebase Storage URLs are converted to authenticated object paths only when their bucket and UID-scoped object path are recognized. Malformed or unrecognized Firebase Storage URLs abort migration without clearing legacy fields, avoiding accidental exposure of tokenized links. Previously issued Firebase download tokens remain bearer links until rotated through a trusted administrative process. For the local rules and Flutter service integration suite, first start a ChromeDriver matching the installed Chrome with `npm exec --yes --package=chromedriver -- chromedriver --port=4444`, then run `firebase emulators:exec --project demo-skillswap --only auth,firestore,storage "node tool/run_scheduling_emulator_tests.mjs"` in another terminal. These tests use emulators and do not connect to production. The app's current iOS bundle ID is `com.example.skillSwap`; make sure the registered Firebase iOS app uses the actual bundle ID configured by the project. Google sign-in and Storage still require valid Console configuration and device/browser testing.

## Notes

- Images other than the student photos were AI-generated. Replace the files in `assets/images/` (keeping the names) to use the original Figma artwork.
- The 8 navigation-only screens use sample data and do not save anything.
- Facebook sign-in remains disabled until its external provider configuration is available.
