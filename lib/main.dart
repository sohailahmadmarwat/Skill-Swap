import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'config/firebase_emulators.dart';
import 'firebase_options.dart';

import 'screens/account_screen.dart';
import 'screens/admin_dashboard_screen.dart';
import 'screens/legal_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'screens/search_screen.dart';
import 'screens/student_detail_screen.dart';
import 'screens/matching_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/request_screen.dart';
import 'screens/swap_requests_screen.dart';
import 'screens/schedule_screen.dart';
import 'screens/messages_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/rating_screen.dart';
import 'screens/edit_profile_screen.dart';
import 'screens/favorites_screen.dart';
import 'screens/email_verification_screen.dart';
import 'models/student.dart';
import 'theme/app_theme.dart';
import 'theme/colors.dart';
import 'widgets/activity_listener.dart';
import 'widgets/app_bootstrap.dart';
import 'widgets/page_frame.dart';
import 'widgets/verified_user_gate.dart';

typedef SessionRestorer = Future<Student?> Function();

// Main function: Entry point of the SkillSwap application.
// Firebase is initialized before the first screen is shown.
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Poppins',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });

  runApp(
    AppBootstrap(
      initialize: () async {
        await ThemeController.instance.load();
        await Firebase.initializeApp(
          options: useFirebaseEmulators
              ? DefaultFirebaseOptions.currentPlatform.copyWith(
                  // A demo project can never reach real data.
                  projectId: 'demo-skillswap',
                  storageBucket: 'demo-skillswap.appspot.com',
                )
              : DefaultFirebaseOptions.currentPlatform,
        );
        if (useFirebaseEmulators) await connectToFirebaseEmulators();
      },
      child: const SkillSwapApp(),
    ),
  );
}

// Screens that make sense on their own after a browser refresh. Others, such as
// a chat, need to know which swap they belong to.
const _reopenable = {
  '/search',
  '/match',
  '/swap-requests',
  '/schedule',
  '/messages',
  '/notifications',
  '/rating',
  '/favorites',
  '/my-profile',
  '/edit-profile',
  '/account',
  '/settings',
  '/admin',
};

// Root widget configuring MaterialApp, theme, and named routes.
class SkillSwapApp extends StatefulWidget {
  const SkillSwapApp({super.key, this.sessionRestorer});

  final SessionRestorer? sessionRestorer;

  @override
  State<SkillSwapApp> createState() => _SkillSwapAppState();
}

class _SkillSwapAppState extends State<SkillSwapApp>
    with WidgetsBindingObserver {
  SessionRestorer? get sessionRestorer => widget.sessionRestorer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ThemeController.instance.addListener(_onThemeChanged);
  }

  @override
  void dispose() {
    ThemeController.instance.removeListener(_onThemeChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() =>
      ThemeController.instance.platformBrightnessChanged();

  /// Screens read the palette directly, so every one of them is rebuilt, not
  /// only those that depend on the Theme. Open screens stay where they are.
  void _onThemeChanged() {
    if (!mounted) return;
    setState(() {});
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  Widget build(BuildContext context) {
    // The app itself: title, colours, first screen and all routes
    return MaterialApp(
      title: 'SkillSwap',
      navigatorKey: appNavigatorKey,
      scaffoldMessengerKey: appMessengerKey,
      debugShowCheckedModeBanner: false,

      theme: buildAppTheme(),
      builder: (context, child) =>
          ActivityListener(child: child ?? const SizedBox.shrink()),

      // Starts on the Splash Screen
      initialRoute: '/',

      // A refreshed or shared web address. Sign-in is restored first, then the
      // same screen is opened again.
      onGenerateInitialRoutes: (address) {
        final name = Uri.tryParse(address)?.path;
        return [
          switch (name) {
            // Legal pages open without signing in
            '/privacy' => MaterialPageRoute<void>(
              settings: RouteSettings(name: name),
              builder: (_) => const PageFrame(child: LegalScreen.privacy()),
            ),
            '/terms' => MaterialPageRoute<void>(
              settings: RouteSettings(name: name),
              builder: (_) => const PageFrame(child: LegalScreen.terms()),
            ),
            // Any other address: restore the sign-in, then open that page
            _ => MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/'),
              builder: (_) => PageFrame(
                child: SplashScreen(
                  sessionRestorer: sessionRestorer,
                  reopen: _reopenable.contains(name) ? name : null,
                ),
              ),
            ),
          },
        ];
      },

      // Navigation: Named routes connecting all screens
      routes: PageFrame.all({
        // Splash: first screen of the app
        '/': (context) => SplashScreen(sessionRestorer: sessionRestorer),
        // Login and sign up
        '/login': (context) => const LoginScreen(),
        // Privacy policy
        '/privacy': (context) => const LegalScreen.privacy(),
        // Terms of use
        '/terms': (context) => const LegalScreen.terms(),
        // Account & Privacy
        '/account': (context) => const VerifiedUserGate(child: AccountScreen()),
        // Settings: change email and password
        '/settings': (context) =>
            const VerifiedUserGate(child: SettingsScreen()),
        // Email verification
        '/verify-email': (context) {
          final arguments = ModalRoute.of(context)?.settings.arguments;
          final values = arguments is Map ? arguments : const {};
          return EmailVerificationScreen(
            department: values['department'] as String?,
            initialMessage: values['initialMessage'] as String?,
          );
        },
        // Home
        '/home': (context) => const VerifiedUserGate(child: HomeScreen()),
        // Search
        '/search': (context) => const VerifiedUserGate(child: SearchScreen()),
        // Profile of another student
        '/student-detail': (context) =>
            const VerifiedUserGate(child: StudentDetailScreen()),
        // Your own profile
        '/my-profile': (context) => const VerifiedUserGate(
          child: StudentDetailScreen(isMyProfile: true),
        ),
        // Matches
        '/match': (context) => const VerifiedUserGate(child: MatchingScreen()),
        // One chat
        '/chat': (context) {
          final arguments = ModalRoute.of(context)?.settings.arguments;
          return VerifiedUserGate(
            child: ChatScreen(
              requestId: arguments is String ? arguments : null,
            ),
          );
        },
        // Send a swap request
        '/request': (context) => const VerifiedUserGate(child: RequestScreen()),
        // My requests: incoming and outgoing
        '/swap-requests': (context) =>
            const VerifiedUserGate(child: SwapRequestsScreen()),
        // Sessions
        '/schedule': (context) {
          final arguments = ModalRoute.of(context)?.settings.arguments;
          return VerifiedUserGate(
            child: ScheduleScreen(
              requestId: arguments is String ? arguments : null,
            ),
          );
        },
        // List of chats
        '/messages': (context) =>
            const VerifiedUserGate(child: MessagesScreen()),
        // Notifications
        '/notifications': (context) =>
            const VerifiedUserGate(child: NotificationsScreen()),
        // Rate a partner
        '/rating': (context) {
          final arguments = ModalRoute.of(context)?.settings.arguments;
          return VerifiedUserGate(
            child: RatingScreen(
              args: arguments is RatingScreenArgs ? arguments : null,
            ),
          );
        },
        // Favorites
        '/favorites': (context) =>
            const VerifiedUserGate(child: FavoritesScreen()),
        // Edit profile
        '/edit-profile': (context) =>
            const VerifiedUserGate(child: EditProfileScreen()),
        // Old address of the edit page, kept so it still works
        '/add-skill': (context) =>
            const VerifiedUserGate(child: EditProfileScreen()),
        // Admin dashboard; the screen checks for admin rights itself
        '/admin': (context) =>
            const VerifiedUserGate(child: AdminDashboardScreen()),
      }),
    );
  }
}
