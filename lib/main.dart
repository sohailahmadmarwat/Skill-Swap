import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';

import 'screens/admin_dashboard_screen.dart';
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
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            disabledBackgroundColor: const Color(0xFF2B2954),
            disabledForegroundColor: AppColors.textSecondary,
            minimumSize: const Size(0, 46),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.accentCyan,
            backgroundColor: const Color(0xB3161536),
            disabledForegroundColor: AppColors.textMuted,
            minimumSize: const Size(0, 46),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            side: const BorderSide(color: Color(0x9938E8FF), width: 1.4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.accentCyan,
            disabledForegroundColor: AppColors.textMuted,
            minimumSize: const Size(0, 42),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0x99161536),
          labelStyle: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 14,
          ),
          hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14),
          errorStyle: const TextStyle(
            color: Color(0xFFFF8A8A),
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(
              color: AppColors.cardBorder,
              width: 1.2,
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(
              color: AppColors.cardBorder,
              width: 1.2,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(
              color: AppColors.accentCyan,
              width: 1.8,
            ),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: AppColors.cardBg,
          contentTextStyle: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            height: 1.35,
          ),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          titleTextStyle: const TextStyle(
            color: Colors.white,
            fontSize: 19,
            fontWeight: FontWeight.bold,
          ),
          contentTextStyle: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 14,
            height: 1.45,
          ),
        ),
        tooltipTheme: TooltipThemeData(
          decoration: BoxDecoration(
            color: AppColors.cardBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.accentCyan),
          ),
          textStyle: const TextStyle(color: Colors.white, fontSize: 12.5),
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
        '/rating': (context) {
          final arguments = ModalRoute.of(context)?.settings.arguments;
          return VerifiedUserGate(
            child: RatingScreen(
              args: arguments is RatingScreenArgs ? arguments : null,
            ),
          );
        },
        '/edit-profile': (context) =>
            const VerifiedUserGate(child: EditProfileScreen()),
        '/add-skill': (context) =>
            const VerifiedUserGate(child: EditProfileScreen()),
        '/admin': (context) =>
            const VerifiedUserGate(child: AdminDashboardScreen()),
      },
    );
  }
}
