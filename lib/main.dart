import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';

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
import 'screens/rating_screen.dart';
import 'screens/edit_profile_screen.dart';
import 'screens/email_verification_screen.dart';
import 'models/student.dart';
import 'theme/colors.dart';
import 'widgets/verified_user_gate.dart';

typedef SessionRestorer = Future<Student?> Function();

// Main function: Entry point of the SkillSwap application.
// Firebase is initialized before the application starts.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  runApp(const SkillSwapApp());
}

// Root widget configuring MaterialApp, theme, and named routes.
class SkillSwapApp extends StatelessWidget {
  const SkillSwapApp({super.key, this.sessionRestorer});

  final SessionRestorer? sessionRestorer;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SkillSwap',
      debugShowCheckedModeBanner: false,

      // Dark Neon Theme configuration
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.transparent,
        primaryColor: AppColors.primary,
        colorScheme: const ColorScheme.dark(
          primary: AppColors.primary,
          secondary: AppColors.accentCyan,
          surface: AppColors.surface,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          foregroundColor: Colors.white,
        ),
      ),

      // Global cosmic neon gradient behind all screens
      builder: (context, child) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.background,
            image: DecorationImage(
              image: AssetImage('assets/images/bg.jpg'),
              fit: BoxFit.cover,
            ),
          ),
          child: child,
        );
      },

      // Starts on the Splash Screen
      initialRoute: '/',

      // Navigation: Named routes connecting all screens
      routes: {
        '/': (context) => SplashScreen(sessionRestorer: sessionRestorer),
        '/login': (context) => const LoginScreen(),
        '/verify-email': (context) {
          final arguments = ModalRoute.of(context)?.settings.arguments;
          final values = arguments is Map ? arguments : const {};
          return EmailVerificationScreen(
            department: values['department'] as String?,
            initialMessage: values['initialMessage'] as String?,
          );
        },
        '/home': (context) => const VerifiedUserGate(child: HomeScreen()),
        '/search': (context) => const VerifiedUserGate(child: SearchScreen()),
        '/student-detail': (context) =>
            const VerifiedUserGate(child: StudentDetailScreen()),
        '/my-profile': (context) => const VerifiedUserGate(
          child: StudentDetailScreen(isMyProfile: true),
        ),
        '/match': (context) => const VerifiedUserGate(child: MatchingScreen()),
        '/chat': (context) {
          final arguments = ModalRoute.of(context)?.settings.arguments;
          return VerifiedUserGate(
            child: ChatScreen(
              requestId: arguments is String ? arguments : null,
            ),
          );
        },
        '/request': (context) => const VerifiedUserGate(child: RequestScreen()),
        '/swap-requests': (context) =>
            const VerifiedUserGate(child: SwapRequestsScreen()),
        '/schedule': (context) {
          final arguments = ModalRoute.of(context)?.settings.arguments;
          return VerifiedUserGate(
            child: ScheduleScreen(
              requestId: arguments is String ? arguments : null,
            ),
          );
        },
        '/messages': (context) =>
            const VerifiedUserGate(child: MessagesScreen()),
        '/rating': (context) => const VerifiedUserGate(child: RatingScreen()),
        '/edit-profile': (context) =>
            const VerifiedUserGate(child: EditProfileScreen()),
        '/add-skill': (context) =>
            const VerifiedUserGate(child: EditProfileScreen()),
      },
    );
  }
}
