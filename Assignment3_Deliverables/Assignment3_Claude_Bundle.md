# SkillSwap — Assignment 3 Complete Context & Source Bundle

## Assignment 3 Requirements (CSC303 Mobile Application Development)
- **Objective:** Turn Assignment 2 screens into an interactive app flow using in-memory List<Student>.
- **Task 1:** Entity class (Student) + List with >= 5 dummy objects.
- **Task 2:** ListView.builder using custom card widget (StudentCard).
- **Task 3:** Navigation across >= 4 connected screens with Navigator.push/pop or named routes; back navigation works everywhere.
- **Task 4:** Send data forward to Detail screen (StudentDetailScreen) via constructor or RouteSettings.
- **Task 5:** Add screen (AddSkillScreen) with Form returns new Student via Navigator.pop(context, value), HomeScreen updates list with setState.
- **Task 6:** Form validation with >= 3 TextFormFields + validators + TextEditingController.
- **Task 7:** SnackBar feedback via ScaffoldMessenger after adding or deleting an item.
- **Task 8:** App structure with Drawer (AppDrawer) and BottomNavigationBar.
- **Bonus (+1):** Hero animation of avatar from StudentCard to StudentDetailScreen, and validated LoginScreen in front of app.

## Core Source Files

### pubspec.yaml
`dart
name: skill_swap
description: "A new Flutter project."
# The following line prevents the package from being accidentally published to
# pub.dev using `flutter pub publish`. This is preferred for private packages.
publish_to: 'none' # Remove this line if you wish to publish to pub.dev

# The following defines the version and build number for your application.
# A version number is three numbers separated by dots, like 1.2.43
# followed by an optional build number separated by a +.
# Both the version and the builder number may be overridden in flutter
# build by specifying --build-name and --build-number, respectively.
# In Android, build-name is used as versionName while build-number used as versionCode.
# Read more about Android versioning at https://developer.android.com/studio/publish/versioning
# In iOS, build-name is used as CFBundleShortVersionString while build-number is used as CFBundleVersion.
# Read more about iOS versioning at
# https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/CoreFoundationKeys.html
# In Windows, build-name is used as the major, minor, and patch parts
# of the product and file versions while build-number is used as the build suffix.
version: 1.0.0+1

environment:
  sdk: ^3.8.0

# Dependencies specify other packages that your package needs in order to work.
# To automatically upgrade your package dependencies to the latest versions
# consider running `flutter pub upgrade --major-versions`. Alternatively,
# dependencies can be manually updated by changing the version numbers below to
# the latest version available on pub.dev. To see which dependencies have newer
# versions available, run `flutter pub outdated`.
dependencies:
  flutter:
    sdk: flutter

  # The following adds the Cupertino Icons font to your application.
  # Use with the CupertinoIcons class for iOS style icons.
  cupertino_icons: ^1.0.8

dev_dependencies:
  flutter_test:
    sdk: flutter

  # The "flutter_lints" package below contains a set of recommended lints to
  # encourage good coding practices. The lint set provided by the package is
  # activated in the `analysis_options.yaml` file located at the root of your
  # package. See that file for information about deactivating specific lint
  # rules and activating additional ones.
  flutter_lints: ^6.0.0

# For information on the generic Dart part of this file, see the
# following page: https://dart.dev/tools/pub/pubspec

# The following section is specific to Flutter packages.
flutter:
  uses-material-design: true

  assets:
    - assets/images/
`

### lib/main.dart
`dart
import 'package:flutter/material.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'screens/search_screen.dart';
import 'screens/student_detail_screen.dart';
import 'screens/matching_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/request_screen.dart';
import 'screens/schedule_screen.dart';
import 'screens/messages_screen.dart';
import 'screens/rating_screen.dart';
import 'screens/edit_profile_screen.dart';
import 'screens/add_skill_screen.dart';
import 'theme/colors.dart';

// main(): Entry point, arrow function (=>) starts the SkillSwap application.
// Demonstrates: Dart main() entry point, arrow syntax, and runApp.
void main() => runApp(const SkillSwapApp());

// StatelessWidget: Root widget configuring MaterialApp, theme, and named routes.
// Demonstrates: StatelessWidget, MaterialApp, ThemeData, ColorScheme,
// and Navigator routing table using Dart Maps.
class SkillSwapApp extends StatelessWidget {
  const SkillSwapApp({super.key});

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
      // Global cosmic neon gradient behind all screens (glass effect)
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
      // Navigation: Named routes map connecting all 13 screens seamlessly
      routes: {
        '/': (context) => const SplashScreen(),
        '/login': (context) => const LoginScreen(),
        '/home': (context) => const HomeScreen(),
        '/search': (context) => const SearchScreen(),
        '/student-detail': (context) => const StudentDetailScreen(),
        '/my-profile': (context) => const StudentDetailScreen(isMyProfile: true),
        '/match': (context) => const MatchingScreen(),
        '/chat': (context) => const ChatScreen(),
        '/request': (context) => const RequestScreen(),
        '/schedule': (context) => const ScheduleScreen(),
        '/messages': (context) => const MessagesScreen(),
        '/rating': (context) => const RatingScreen(),
        '/edit-profile': (context) => const EditProfileScreen(),
        '/add-skill': (context) => const AddSkillScreen(),
      },
    );
  }
}

`

### lib/models/student.dart
`dart
// Map (const, key -> value): skill name -> category. Used for filter chips and search.
// Dart Maps & const collection
const Map<String, String> skillCategories = {
  'Flutter': 'Coding',
  'Python': 'Coding',
  'JavaScript': 'Coding',
  'Web Development': 'Coding',
  'ML/AI Developer': 'Coding',
  'Data Science': 'Coding',
  'Data Structures': 'Coding',
  'Graphic Design': 'Design',
  'UI/UX Design': 'Design',
  'Figma': 'Design',
  'English': 'Languages',
  'English Speaking': 'Languages',
  'Spanish': 'Languages',
  'Guitar': 'Music',
  'Piano': 'Music',
  'Sports': 'Sports',
  'Academic': 'Academic',
};

// Function: finds the category of a skill (case-insensitive), or 'Others'.
// Dart Functions, while loop, conditional operator
String categoryOf(String skill) {
  final wanted = skill.trim().toLowerCase();
  final entries = skillCategories.entries.toList();
  var i = 0;
  while (i < entries.length) {
    if (entries[i].key.toLowerCase() == wanted) return entries[i].value;
    i++;
  }
  return 'Others';
}

// Class: Model representing a student
// Dart Classes, final fields, data types (String, double, int, nullable String?)
class Student {
  final String name;
  final String email;
  final String department;
  final String teaches;
  final String wants;
  final double rating;
  final int reviews;
  final List<String> teachSkills;
  final List<String> learnSkills;
  final String bio;

  // Asset path of the avatar (nullable String?).
  // If null or empty, avatar displays the first letter of their name dynamically!
  final String? image;

  // const constructor with named and required parameters
  const Student({
    required this.name,
    this.email = '',
    required this.department,
    required this.teaches,
    required this.wants,
    required this.rating,
    this.reviews = 0,
    this.teachSkills = const [],
    this.learnSkills = const [],
    this.bio = 'Love coding, tech and learning new things. Let\'s exchange skills! 🚀',
    this.image,
  });

  // Getter: Extracts the first letter of the student's name for avatar fallback
  // Dart String indexing, toUpperCase(), conditional operator
  String get firstLetter =>
      name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';

  // Getter with arrow function (=>): category of the skill this student teaches
  String get category => categoryOf(teaches);

  // Record: both skills of a swap bundled in one value (Dart Records)
  (String, String) get skillPair => (teaches, wants);

  // Conditional operator: brand-new students show 'New', otherwise rating string
  String get ratingLabel => rating == 0 ? 'New' : '$rating';
}

// Task 1: In-memory List of at least 5 dummy Student objects for Assignment 3.
const List<Student> dummyStudents = [
  Student(
    name: 'Ayesha Khan',
    email: 'ayesha.khan@skillswap.edu',
    department: 'SE - 2nd Year',
    teaches: 'UI/UX Design',
    wants: 'Web Development',
    rating: 4.9,
    reviews: 14,
    image: null, // Demonstrates first-letter 'A' fallback!
    teachSkills: ['UI/UX Design', 'Figma', 'Prototyping'],
    learnSkills: ['Flutter', 'Web Development'],
  ),
  Student(
    name: 'Sohail Ahmad',
    email: 'sohail.ahmad@skillswap.edu',
    department: 'CS - 3rd Year',
    teaches: 'Python',
    wants: 'Figma',
    rating: 4.8,
    reviews: 12,
    image: 'assets/images/student1.png',
    teachSkills: [
      'Python',
      'Web Development',
      'UI/UX Design',
      'Data Structures',
    ],
    learnSkills: ['Figma', 'Graphic Design', 'Machine Learning'],
  ),
  Student(
    name: 'Sara Ahmed',
    email: 'sara.ahmed@skillswap.edu',
    department: 'SE - 2nd Year',
    teaches: 'Graphic Design',
    wants: 'Python',
    rating: 4.6,
    reviews: 8,
    image: 'assets/images/student4.png',
    teachSkills: ['Design', 'Figma', 'Graphic Design'],
    learnSkills: ['Python', 'Dart'],
  ),
  Student(
    name: 'Usman Tariq',
    email: 'usman.tariq@skillswap.edu',
    department: 'CS - 4th Year',
    teaches: 'Data Science',
    wants: 'Devops',
    rating: 4.7,
    reviews: 10,
    image: 'assets/images/student3.png',
    teachSkills: ['Data Science', 'Machine Learning', 'Python'],
    learnSkills: ['Devops', 'Cloud'],
  ),
  Student(
    name: 'Hamza Malik',
    email: 'hamza.malik@skillswap.edu',
    department: 'BEE - 2nd Semester',
    teaches: 'Guitar',
    wants: 'English Speaking',
    rating: 4.2,
    reviews: 5,
    image: null, // Demonstrates first-letter 'H' fallback!
    teachSkills: ['Guitar', 'Music Theory'],
    learnSkills: ['English Speaking'],
  ),
  Student(
    name: 'Zainab Ali',
    email: 'zainab.ali@skillswap.edu',
    department: 'CS - 3rd Year',
    teaches: 'Flutter',
    wants: 'Data Science',
    rating: 4.9,
    reviews: 9,
    image: null,
    teachSkills: ['Flutter', 'Dart', 'Mobile UI'],
    learnSkills: ['Data Science', 'Python'],
  ),
];


`

### lib/models/user_session.dart
`dart
import 'student.dart';

// UserSession: Central session management for the authenticated user.
// Demonstrates: Dart Classes, static variables, methods, String processing,
// and null safety.
class UserSession {
  // Currently authenticated user (defaults to Yahya Khokhar)
  static Student currentUser = const Student(
    name: 'Yahya Khokhar',
    department: 'CS - 2nd Year',
    teaches: 'Python',
    wants: 'UI/UX Design',
    rating: 4.9,
    reviews: 16,
    image: 'assets/images/student2.png',
    bio: 'Tech enthusiast | Love coding, design and learning new skills. 🚀',
    teachSkills: ['Python', 'Web Development', 'UI/UX Design'],
    learnSkills: ['Flutter', 'Devops', 'Cloud'],
  );

  // Authenticate user dynamically on Login or Sign Up
  static void login({
    required String nameOrEmail,
    String? department,
  }) {
    String clean = nameOrEmail.trim();
    if (clean.contains('@')) {
      clean = clean.split('@').first;
    }

    String formattedName;
    if (clean.toLowerCase().contains('yahya')) {
      formattedName = 'Yahya Khokhar';
    } else if (clean.isNotEmpty) {
      // Capitalize user-provided name
      formattedName = clean
          .split(RegExp(r'[\s._]+'))
          .where((part) => part.isNotEmpty)
          .map((part) => part[0].toUpperCase() + part.substring(1).toLowerCase())
          .join(' ');
    } else {
      formattedName = 'Yahya Khokhar';
    }

    final dept = (department != null && department.trim().isNotEmpty)
        ? department.trim()
        : 'CS - 2nd Year';

    currentUser = Student(
      name: formattedName,
      department: dept,
      teaches: 'Python',
      wants: 'UI/UX Design',
      rating: 4.9,
      reviews: 16,
      image: formattedName.toLowerCase().contains('yahya')
          ? 'assets/images/student2.png'
          : null, // Dynamic first-letter fallback for any other logged-in user!
      bio: 'Tech enthusiast | Love coding, design and learning new skills. 🚀',
      teachSkills: ['Python', 'Web Development', 'UI/UX Design'],
      learnSkills: ['Flutter', 'Devops', 'Cloud'],
    );
  }

  // Update profile from Edit Profile screen
  static void updateProfile(Student updated) {
    currentUser = updated;
  }
}

`

### lib/widgets/user_avatar.dart
`dart
import 'package:flutter/material.dart';
import '../theme/colors.dart';

// StatelessWidget: Reusable avatar with dynamic first-letter fallback.
// If the student/user does NOT have an image, it renders their name's first letter.
// Flutter Widgets: StatelessWidget, CircleAvatar, Container, Text, BoxDecoration.
class UserAvatar extends StatelessWidget {
  final String name;
  final String? image;
  final double radius;
  final bool showGlow;
  final VoidCallback? onTap;

  const UserAvatar({
    super.key,
    required this.name,
    this.image,
    this.radius = 24,
    this.showGlow = false,
    this.onTap,
  });

  // Function with conditional operator to get first letter safely
  String _getFirstLetter(String val) {
    final clean = val.trim();
    return clean.isNotEmpty ? clean[0].toUpperCase() : '?';
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = image != null && image!.trim().isNotEmpty;
    final initial = _getFirstLetter(name);

    final avatar = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // Conditional operator: Add neon glow border if showGlow is true
        boxShadow: showGlow
            ? [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.6),
                  blurRadius: 10,
                  spreadRadius: 2,
                ),
              ]
            : null,
        border: Border.all(
          color: showGlow ? AppColors.accentCyan : AppColors.cardBorder,
          width: showGlow ? 2.0 : 1.2,
        ),
      ),
      // CircleAvatar: displays image if present, otherwise displays first letter of name
      child: CircleAvatar(
        radius: radius,
        backgroundColor: AppColors.primary,
        backgroundImage: hasImage ? AssetImage(image!) : null,
        child: !hasImage
            ? Text(
                initial,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: radius * 0.9,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              )
            : null,
      ),
    );

    // If onTap is provided, wrap with GestureDetector
    if (onTap != null) {
      return GestureDetector(onTap: onTap, child: avatar);
    }
    return avatar;
  }
}

`

### lib/widgets/student_card.dart
`dart
import 'package:flutter/material.dart';
import '../models/student.dart';
import '../theme/colors.dart';
import 'user_avatar.dart';

// Reusable StatelessWidget: Card displaying student information in dark neon glassmorphism.
// Demonstrates: StatelessWidget, Card, Row, Column, SizedBox, Container, CircleAvatar fallback,
// Buttons, Icons, GestureDetector, and Navigation.
class StudentCard extends StatelessWidget {
  final Student student;
  final bool isFavorite;
  final VoidCallback? onFavoriteToggle;
  final VoidCallback? onConnect;
  final VoidCallback? onDelete;
  final String? heroTag;

  const StudentCard({
    super.key,
    required this.student,
    this.isFavorite = false,
    this.onFavoriteToggle,
    this.onConnect,
    this.onDelete,
    this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    final avatar = UserAvatar(
      name: student.name,
      image: student.image,
      radius: 26,
      showGlow: true,
    );

    // Container with glassmorphism border and background
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: AppColors.glassBoxDecoration(radius: 18),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          // Navigation: Opens Student Profile with arguments
          onTap: () {
            Navigator.pushNamed(
              context,
              '/student-detail',
              arguments: student,
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                // Top row: Avatar (first letter if no image), Info, and Actions
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Bonus: Hero animation on student avatar from list to detail screen
                    if (heroTag != null)
                      Hero(tag: heroTag!, child: avatar)
                    else
                      avatar,
                    const SizedBox(width: 14),
                    // Expanded column with name and department
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            student.name,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            student.department,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Heart favorite toggle button
                    if (onFavoriteToggle != null)
                      GestureDetector(
                        onTap: onFavoriteToggle,
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF23224B),
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          child: Icon(
                            isFavorite ? Icons.favorite : Icons.favorite_border,
                            color: isFavorite ? Colors.redAccent : AppColors.textMuted,
                            size: 18,
                          ),
                        ),
                      ),
                    if (onDelete != null) ...[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: 'Remove ${student.name}',
                        child: GestureDetector(
                          onTap: onDelete,
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF23224B),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.redAccent.withValues(alpha: 0.4),
                              ),
                            ),
                            child: const Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.redAccent,
                              size: 18,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    // Rating Badge (Container + Row + Icon + Text)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.accentGold.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.accentGold.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star,
                            color: AppColors.accentGold,
                            size: 14,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            student.ratingLabel,
                            style: const TextStyle(
                              color: AppColors.accentGold,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Bottom row: Teaches pill, swap icon, Wants pill
                Row(
                  children: [
                    Expanded(
                      child: _buildSkillPill(
                        label: 'Teaches',
                        value: student.teaches,
                        color: AppColors.primary,
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Icon(
                        Icons.swap_horiz,
                        color: AppColors.accentCyan,
                        size: 20,
                      ),
                    ),
                    Expanded(
                      child: _buildSkillPill(
                        label: 'Wants',
                        value: student.wants,
                        color: AppColors.accentPink,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Helper widget function returning a styled skill container
  Widget _buildSkillPill({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

`

### lib/widgets/app_drawer.dart
`dart
import 'package:flutter/material.dart';
import '../models/user_session.dart';
import '../theme/colors.dart';
import 'user_avatar.dart';

// Screen 13 in Mockup: Navigation Drawer / Sidebar
// Demonstrates: Drawer, ListView, ListTile, CircleAvatar (first-letter fallback),
// Row, Column, Container, Icons, Buttons, and Navigation.
class AppDrawer extends StatelessWidget {
  final String currentRoute;

  const AppDrawer({super.key, this.currentRoute = '/home'});

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: AppColors.surface,
      child: Column(
        children: [
          // Header Container with user profile (Clickable -> Opens My Profile)
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                Navigator.pop(context);
                Navigator.pushNamed(context, '/my-profile');
              },
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 50, 20, 20),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF261D52), AppColors.surface],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: Row(
                  children: [
                    // User Avatar with dynamic first letter fallback for logged-in user
                    UserAvatar(
                      name: UserSession.currentUser.name,
                      image: UserSession.currentUser.image,
                      radius: 28,
                      showGlow: true,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            UserSession.currentUser.name,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            UserSession.currentUser.department,
                            style: TextStyle(
                              color: AppColors.accentCyan.withValues(
                                alpha: 0.9,
                              ),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right,
                      color: AppColors.textMuted,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(color: AppColors.cardBorder, height: 1),

          // Menu List of ListTiles
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 10),
              children: [
                _buildDrawerItem(
                  context: context,
                  icon: Icons.home_outlined,
                  title: 'Home',
                  isSelected: currentRoute == '/home',
                  onTap: () {
                    Navigator.pop(context);
                    if (currentRoute != '/home') {
                      Navigator.pushReplacementNamed(context, '/home');
                    }
                  },
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.person_outline,
                  title: 'My Profile',
                  isSelected: currentRoute == '/my-profile',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/my-profile');
                  },
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.swap_horiz,
                  title: 'My Requests',
                  isSelected: currentRoute == '/request',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/request');
                  },
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.chat_bubble_outline,
                  title: 'Messages',
                  badge: '1',
                  isSelected: currentRoute == '/messages',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/messages');
                  },
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.settings_outlined,
                  title: 'Settings',
                  isSelected: currentRoute == '/edit-profile',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/edit-profile');
                  },
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.help_outline,
                  title: 'Help & Support',
                  onTap: () {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Help & Support: support@skillswap.edu'),
                      ),
                    );
                  },
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Divider(color: AppColors.cardBorder),
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.logout,
                  title: 'Log Out',
                  isDestructive: true,
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushReplacementNamed(context, '/login');
                  },
                ),
              ],
            ),
          ),

          // Footer with mountain landscape aesthetic and slogan
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.surface, const Color(0xFF1D1B42)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.terrain,
                      color: AppColors.primaryLight,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'SkillSwap Platform',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Better Skills,\nBigger Opportunities',
                  style: TextStyle(
                    color: AppColors.accentCyan,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Helper widget function for each Drawer ListTile
  Widget _buildDrawerItem({
    required BuildContext context,
    required IconData icon,
    required String title,
    String? badge,
    bool isSelected = false,
    bool isDestructive = false,
    required VoidCallback onTap,
  }) {
    final activeColor = isDestructive
        ? Colors.redAccent
        : (isSelected ? AppColors.accentCyan : AppColors.textSecondary);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      decoration: BoxDecoration(
        color: isSelected
            ? AppColors.primary.withValues(alpha: 0.15)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: isSelected
            ? Border.all(color: AppColors.primary.withValues(alpha: 0.4))
            : null,
      ),
      child: ListTile(
        leading: Icon(icon, color: activeColor, size: 22),
        title: Text(
          title,
          style: TextStyle(
            color: isDestructive ? Colors.redAccent : AppColors.textPrimary,
            fontSize: 15,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        trailing: badge != null
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  badge,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              )
            : null,
        onTap: onTap,
      ),
    );
  }
}

`

### lib/screens/splash_screen.dart
`dart
import 'package:flutter/material.dart';
import '../theme/colors.dart';

// Screen 1: Splash Screen
// Demonstrates: StatelessWidget, Stack, Container, BoxDecoration, Image.asset,
// Column, SizedBox, ElevatedButton, Text, and Navigation.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // Cosmic background image
          Positioned.fill(
            child: Image.asset('assets/images/bg.jpg', fit: BoxFit.cover),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Glowing logo
                              Container(
                                width: 96,
                                height: 96,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.primary.withValues(alpha: 0.6),
                                      blurRadius: 30,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: ClipOval(
                                  child: Image.asset('assets/images/logo.jpg', fit: BoxFit.cover),
                                ),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'SkillSwap',
                                style: TextStyle(
                                  fontSize: 38,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Share Skills  •  Learn Together  •  Grow',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              const SizedBox(height: 20),

                              // 3D students illustration with soft glow
                              Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(28),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.primary.withValues(alpha: 0.4),
                                      blurRadius: 30,
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(28),
                                  child: Image.asset(
                                    'assets/images/splash.jpg',
                                    height: 260,
                                    width: double.infinity,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 24),

                              // Get Started button
                              Container(
                                width: double.infinity,
                                height: 54,
                                decoration: BoxDecoration(
                                  gradient: AppColors.primaryGradient,
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.primary.withValues(alpha: 0.5),
                                      blurRadius: 20,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.transparent,
                                    shadowColor: Colors.transparent,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  onPressed: () {
                                    Navigator.pushReplacementNamed(context, '/login');
                                  },
                                  child: const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        'Get Started',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                      SizedBox(width: 8),
                                      Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 20),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),

                              // Loading progress bar (as in Figma)
                              Container(
                                width: 70,
                                height: 4,
                                decoration: BoxDecoration(
                                  gradient: AppColors.primaryGradient,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

`

### lib/screens/login_screen.dart
`dart
import 'package:flutter/material.dart';
import '../models/user_session.dart';
import '../theme/colors.dart';

// Screen 2: Login & Sign Up Screen (1 of 5 Fully Functional Screens)
// Demonstrates: StatefulWidget, setState, TextEditingController, Form validation with
// Dart Records: (bool, String), Conditional operator, Row, Column, Container,
// Buttons, Icons, GestureDetector, and Navigation.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  // Mode flag: true for Login, false for Sign Up
  bool _isLogin = true;

  // TextEditingControllers: Reads user inputs
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _deptController = TextEditingController();

  // State variables changed with setState
  bool _obscurePassword = true;
  bool _rememberMe = true;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _deptController.dispose();
    super.dispose();
  }

  // Dart Records: Function returning a Record (bool isValid, String errorMessage)
  (bool, String) _validateEmail(String email) {
    if (email.trim().isEmpty) return (false, 'Email or username is required');
    if (_isLogin) {
      if (email.length < 3) return (false, 'Must be at least 3 characters');
    } else {
      if (!email.contains('@') || !email.contains('.')) {
        return (false, 'Enter a valid student email');
      }
    }
    return (true, '');
  }

  (bool, String) _validatePassword(String password) {
    if (password.isEmpty) return (false, 'Password is required');
    if (password.length < 6) return (false, 'At least 6 characters required');
    return (true, '');
  }

  (bool, String) _validateName(String name) {
    if (name.trim().isEmpty) return (false, 'Full name is required');
    return (true, '');
  }

  // Handle form submission (Login or Sign Up)
  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    // Set the global authenticated user session dynamically
    UserSession.login(
      nameOrEmail: _isLogin ? _emailController.text : _nameController.text,
      department: _deptController.text,
    );

    // Navigation: Proceed to Home Screen upon successful validation
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.cardBg,
        content: Text(
          _isLogin
              ? 'Welcome back, ${UserSession.currentUser.name}!'
              : 'Account created for ${UserSession.currentUser.name}!',
          style: const TextStyle(color: AppColors.accentCyan),
        ),
      ),
    );
    Navigator.pushReplacementNamed(context, '/home');
  }

  // Shared dark neon InputDecoration helper
  InputDecoration _inputDecoration({
    required String hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
    String? errorText,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14),
      errorText: errorText,
      prefixIcon: Icon(prefixIcon, color: AppColors.accentCyan, size: 20),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: const Color(0x80161536),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.cardBorder, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.8),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.8),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),

              // Header: Title on Left, 3D Glowing Purple Gem on Right (Figma Screen 2)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isLogin ? 'Welcome Back 👋' : 'Create Account 🚀',
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _isLogin
                              ? 'Log in to continue your skill journey'
                              : 'Join the student skill-swapping network',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  // SkillSwap logo
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.5),
                          blurRadius: 18,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: Image.asset('assets/images/logo.jpg', fit: BoxFit.cover),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),

              // Pill Tab Switcher: [ Login | Sign Up ]
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0x80161536),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          setState(() {
                            _isLogin = true;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            gradient: _isLogin ? AppColors.primaryGradient : null,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Center(
                            child: Text(
                              'Login',
                              style: TextStyle(
                                color: _isLogin ? Colors.white : AppColors.textSecondary,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          setState(() {
                            _isLogin = false;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            gradient: !_isLogin ? AppColors.primaryGradient : null,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Center(
                            child: Text(
                              'Sign Up',
                              style: TextStyle(
                                color: !_isLogin ? Colors.white : AppColors.textSecondary,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              Form(
                key: _formKey,
                child: Column(
                  children: [
                    // Extra Sign Up Fields
                    if (!_isLogin) ...[
                      TextFormField(
                        controller: _nameController,
                        style: const TextStyle(color: Colors.white),
                        decoration: _inputDecoration(
                          hintText: 'Full Name',
                          prefixIcon: Icons.person_outline,
                        ),
                        validator: (value) {
                          final (ok, msg) = _validateName(value ?? '');
                          return ok ? null : msg;
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _deptController,
                        style: const TextStyle(color: Colors.white),
                        decoration: _inputDecoration(
                          hintText: 'Department / Year (e.g. CS - 2nd Year)',
                          prefixIcon: Icons.school_outlined,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Email / Username TextFormField
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDecoration(
                        hintText: _isLogin ? 'Email or Username' : 'Student Email',
                        prefixIcon: Icons.email_outlined,
                        suffixIcon: _isLogin
                            ? const Icon(
                                Icons.arrow_forward_ios_rounded,
                                color: AppColors.textMuted,
                                size: 14,
                              )
                            : null,
                      ),
                      validator: (value) {
                        final (ok, msg) = _validateEmail(value ?? '');
                        return ok ? null : msg;
                      },
                    ),
                    const SizedBox(height: 14),

                    // Password TextFormField with Eye Toggle
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      style: const TextStyle(color: Colors.white),
                      decoration: _inputDecoration(
                        hintText: 'Password',
                        prefixIcon: Icons.lock_outline,
                        suffixIcon: GestureDetector(
                          onTap: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                          child: Icon(
                            _obscurePassword ? Icons.visibility_off : Icons.visibility,
                            color: AppColors.textMuted,
                            size: 20,
                          ),
                        ),
                      ),
                      validator: (value) {
                        final (ok, msg) = _validatePassword(value ?? '');
                        return ok ? null : msg;
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Remember Me & Forgot Password Row
              if (_isLogin)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          height: 24,
                          width: 24,
                          child: Checkbox(
                            value: _rememberMe,
                            activeColor: AppColors.primary,
                            checkColor: Colors.white,
                            side: const BorderSide(color: AppColors.cardBorder, width: 1.5),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(5),
                            ),
                            onChanged: (val) {
                              setState(() {
                                _rememberMe = val ?? false;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Remember me',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    GestureDetector(
                      onTap: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Password reset instructions sent to email'),
                          ),
                        );
                      },
                      child: const Text(
                        'Forgot Password?',
                        style: TextStyle(
                          color: AppColors.accentCyan,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 24),

              // Full-Width Gradient CTA Button: Log In / Sign Up
              Container(
                width: double.infinity,
                height: 52,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.4),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _submit,
                  child: Text(
                    _isLogin ? 'Log In' : 'Create Account',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // "— or continue with —" Divider
              Row(
                children: [
                  const Expanded(child: Divider(color: AppColors.cardBorder)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'or continue with',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const Expanded(child: Divider(color: AppColors.cardBorder)),
                ],
              ),
              const SizedBox(height: 20),

              // Social Buttons Row: Google & Facebook
              Row(
                children: [
                  Expanded(
                    child: _buildSocialButton(
                      label: 'Google',
                      icon: Icons.g_mobiledata_rounded,
                      iconColor: Colors.redAccent,
                      onTap: () {
                        Navigator.pushReplacementNamed(context, '/home');
                      },
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildSocialButton(
                      label: 'Facebook',
                      icon: Icons.facebook,
                      iconColor: const Color(0xFF1877F2),
                      onTap: () {
                        Navigator.pushReplacementNamed(context, '/home');
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Bottom Account Toggle Text
              Center(
                child: GestureDetector(
                  onTap: () {
                    setState(() {
                      _isLogin = !_isLogin;
                    });
                  },
                  child: RichText(
                    text: TextSpan(
                      text: _isLogin ? "Don't have an account? " : "Already have an account? ",
                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                      children: [
                        TextSpan(
                          text: _isLogin ? 'Sign Up' : 'Log In',
                          style: const TextStyle(
                            color: AppColors.accentCyan,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  // Helper widget function for social login buttons
  Widget _buildSocialButton({
    required String label,
    required IconData icon,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: const Color(0x80161536),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: iconColor, size: 24),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

`

### lib/screens/home_screen.dart
`dart
import 'package:flutter/material.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../theme/colors.dart';
import '../widgets/app_drawer.dart';
import '../widgets/student_card.dart';
import '../widgets/user_avatar.dart';

// Screen 3: Home Screen (2 of 5 Fully Functional Screens)
// Demonstrates: StatefulWidget, setState, Dynamic Greetings based on DateTime,
// ListView.builder, Sets, Maps, Conditional operators, Card, ListTile,
// UserAvatar with first-letter fallback, BottomNavigationBar, and Navigation.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  // Active Bottom Navigation tab index
  int _currentTabIndex = 0;

  // Selected Category filter using Dart Sets (prevents duplicates)
  final Set<String> _selectedCategories = {};
  final Set<String> _favorites = {};

  // Search query controller & state
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  // Notifications state
  bool _hasUnreadNotification = true;
  final List<String> _notifications = [
    'Sara Ahmed sent you a swap request for Figma!',
    'Ayesha Khan is now available for UI/UX Design.',
  ];

  // Master list of students (Task 1: initialized from 6 dummy objects in memory)
  final List<Student> _students = List.of(dummyStudents);

  Future<void> _openAddStudentScreen() async {
    final result = await Navigator.pushNamed(context, '/add-skill');
    if (!mounted || result is! Student) return;

    setState(() {
      _students.insert(0, result);
    });

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: AppColors.cardBg,
          content: Text(
            '${result.name} added to SkillSwap!',
            style: const TextStyle(color: AppColors.accentCyan),
          ),
        ),
      );
  }

  void _deleteStudent(Student student) {
    final removedIndex = _students.indexOf(student);
    if (removedIndex == -1) return;

    setState(() {
      _students.removeAt(removedIndex);
      _favorites.remove(student.name);
    });

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: AppColors.cardBg,
          content: Text(
            'Removed ${student.name} from the list',
            style: const TextStyle(color: Colors.white),
          ),
          action: SnackBarAction(
            label: 'Undo',
            textColor: AppColors.accentCyan,
            onPressed: () {
              if (!mounted) return;
              setState(() {
                _students.insert(
                  removedIndex.clamp(0, _students.length),
                  student,
                );
              });
            },
          ),
        ),
      );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // Dynamic Greeting Function using DateTime and Conditional operators
  String _getDynamicGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) {
      return 'Good morning';
    } else if (hour < 17) {
      return 'Good afternoon';
    } else {
      return 'Good evening';
    }
  }

  // Filtered list of students based on search query and category sets
  List<Student> get _filteredStudents {
    final currentUserName = UserSession.currentUser.name.trim().toLowerCase();
    return _students.where((student) {
      // Exclude logged in user from peer swapper listing
      if (student.name.trim().toLowerCase() == currentUserName) {
        return false;
      }

      final matchesQuery =
          _searchQuery.isEmpty ||
          student.name.toLowerCase().contains(_searchQuery) ||
          student.teaches.toLowerCase().contains(_searchQuery) ||
          student.wants.toLowerCase().contains(_searchQuery);

      final matchesCategory =
          _selectedCategories.isEmpty ||
          _selectedCategories.contains(student.category);

      return matchesQuery && matchesCategory;
    }).toList();
  }

  // Toggle favorite using Dart Set.add / remove
  void _toggleFavorite(String name) {
    setState(() {
      if (!_favorites.add(name)) {
        _favorites.remove(name);
      }
    });
  }

  // Toggle category filter
  void _toggleCategory(String category) {
    setState(() {
      if (_selectedCategories.contains(category)) {
        _selectedCategories.remove(category);
      } else {
        _selectedCategories.clear(); // single category focus or toggle
        _selectedCategories.add(category);
      }
    });
  }

  // Interactive notifications modal sheet
  void _showNotificationsSheet() {
    setState(() {
      _hasUnreadNotification = false;
    });

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF131230),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Notifications',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (_notifications.isNotEmpty)
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _notifications.clear();
                              _hasUnreadNotification = false;
                            });
                            setSheetState(() {});
                          },
                          child: const Text(
                            'Clear All',
                            style: TextStyle(color: AppColors.accentCyan),
                          ),
                        ),
                    ],
                  ),
                  const Divider(color: AppColors.cardBorder),
                  if (_notifications.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'No new notifications',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                    )
                  else
                    ..._notifications.map((notif) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: AppColors.glassBoxDecoration(radius: 12),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.notifications_active_rounded,
                              color: AppColors.accentCyan,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                notif,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleStudents = _filteredStudents;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Colors.transparent,
      drawer: const AppDrawer(currentRoute: '/home'),
      // Safe Area Body
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.only(bottom: 88),
          itemCount: visibleStudents.length + 1,
          itemBuilder: (context, index) {
            // Index 0 renders the full Home Dashboard header
            if (index == 0) {
              return _buildDashboardHeader();
            }
            final student = visibleStudents[index - 1];
            return StudentCard(
              student: student,
              heroTag: 'student-avatar-${student.name}',
              isFavorite: _favorites.contains(student.name),
              onFavoriteToggle: () => _toggleFavorite(student.name),
              onDelete: () => _deleteStudent(student),
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        onPressed: _openAddStudentScreen,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text(
          'Add Swapper',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      // Bottom Navigation Bar with dark neon styling
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  // Everything above the student list (Header, Banner, Categories, Match card)
  Widget _buildDashboardHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),

          // Top Bar: App title, Notification Bell, User Avatar (opens Drawer)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Logo & App Name
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.swap_horiz_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'SkillSwap',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
              // Notification Bell & Yahya Avatar
              Row(
                children: [
                  // Bell Icon with unread badge
                  Stack(
                    children: [
                      IconButton(
                        icon: const Icon(
                          Icons.notifications_outlined,
                          color: Colors.white,
                          size: 24,
                        ),
                        onPressed: _showNotificationsSheet,
                      ),
                      if (_hasUnreadNotification && _notifications.isNotEmpty)
                        Positioned(
                          right: 12,
                          top: 12,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Colors.redAccent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  // User Avatar: Clicking opens Drawer
                  UserAvatar(
                    name: UserSession.currentUser.name,
                    image: UserSession.currentUser.image,
                    radius: 18,
                    showGlow: true,
                    onTap: () {
                      _scaffoldKey.currentState?.openDrawer();
                    },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Dynamic Greeting Header based on DateTime.now().hour and logged-in user
          Text(
            '${_getDynamicGreeting()}, ${UserSession.currentUser.name.split(' ').first} 👋',
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'What skill do you want to learn today?',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 18),

          // Search Bar TextField with onChanged listener
          Container(
            decoration: BoxDecoration(
              color: const Color(0x80161536),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: TextField(
              controller: _searchController,
              style: const TextStyle(color: Colors.white),
              onChanged: (val) {
                setState(() {
                  _searchQuery = val.trim().toLowerCase();
                });
              },
              decoration: InputDecoration(
                hintText: 'Search for skills, users, or categories...',
                hintStyle: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 13,
                ),
                prefixIcon: const Icon(
                  Icons.search,
                  color: AppColors.accentCyan,
                  size: 20,
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(
                          Icons.close,
                          color: AppColors.textMuted,
                          size: 18,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _searchQuery = '';
                          });
                        },
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Featured Card: "Exchange Skills Not Money"
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: AppColors.bannerGradient,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.35),
                  blurRadius: 18,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Exchange Skills\nNot Money',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Teach what you know,\nLearn what you love.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                // 3D high-five image
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset(
                    'assets/images/highfive.jpg',
                    width: 96,
                    height: 96,
                    fit: BoxFit.cover,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // Section 1: Popular Categories (with "See All")
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Popular Categories',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              GestureDetector(
                onTap: () {
                  setState(() {
                    _selectedCategories.clear();
                  });
                },
                child: const Text(
                  'See All',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.accentCyan,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Horizontal Category Chips
          Row(
            children: [
              _buildCategoryTile(
                'Coding',
                Icons.code_rounded,
                AppColors.accentCyan,
              ),
              const SizedBox(width: 10),
              _buildCategoryTile(
                'Design',
                Icons.palette_outlined,
                AppColors.accentPink,
              ),
              const SizedBox(width: 10),
              _buildCategoryTile(
                'Languages',
                Icons.language_rounded,
                AppColors.primaryLight,
              ),
              const SizedBox(width: 10),
              _buildCategoryTile(
                'Music',
                Icons.headphones_rounded,
                AppColors.accentGold,
              ),
            ],
          ),
          const SizedBox(height: 22),

          // Section 2: New Matches For You (with Ayesha Khan card)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'New Matches For You',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              GestureDetector(
                onTap: () {
                  Navigator.pushNamed(context, '/search');
                },
                child: const Text(
                  'See All',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.accentCyan,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Featured Match Card (Ayesha Khan)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: AppColors.glassBoxDecoration(radius: 16),
            child: Row(
              children: [
                // Avatar with dynamic 'A' first-letter fallback
                const UserAvatar(
                  name: 'Ayesha Khan',
                  image: null,
                  radius: 24,
                  showGlow: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Ayesha Khan',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Web Development • UI/UX Design',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 6),
                      // Skill hashtags (Wrap prevents any overflow)
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _buildHashTag('#Figma'),
                          _buildHashTag('#Design'),
                          _buildHashTag('#UI/UX'),
                        ],
                      ),
                    ],
                  ),
                ),
                // Gradient "Connect" Button
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () {
                    // Navigate to Send Swap Request screen
                    Navigator.pushNamed(context, '/request');
                  },
                  child: const Text(
                    'Connect',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Section 3: Available Matches Title
          Text(
            _selectedCategories.isEmpty
                ? 'All Skill Swappers (${_filteredStudents.length})'
                : 'Filtered: ${_selectedCategories.first} (${_filteredStudents.length})',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  // Helper widget function for category card
  Widget _buildCategoryTile(String title, IconData icon, Color color) {
    final isSelected = _selectedCategories.contains(title);
    return Expanded(
      child: GestureDetector(
        onTap: () => _toggleCategory(title),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: isSelected
                ? color.withValues(alpha: 0.25)
                : const Color(0x80161536),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? color : AppColors.cardBorder,
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 6),
              Text(
                title,
                style: TextStyle(
                  color: isSelected ? Colors.white : AppColors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Small hashtag chip
  Widget _buildHashTag(String tag) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        tag,
        style: const TextStyle(
          color: AppColors.accentCyan,
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  // Bottom Navigation Bar with dark neon glass styling
  Widget _buildBottomNav() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF100F29),
        border: Border(top: BorderSide(color: AppColors.cardBorder, width: 1)),
      ),
      child: BottomNavigationBar(
        currentIndex: _currentTabIndex,
        backgroundColor: Colors.transparent,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: AppColors.primaryLight,
        unselectedItemColor: AppColors.textMuted,
        selectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
        unselectedLabelStyle: const TextStyle(fontSize: 12),
        onTap: (index) {
          setState(() {
            _currentTabIndex = index;
          });
          if (index == 1) {
            Navigator.pushNamed(context, '/search');
          } else if (index == 2) {
            Navigator.pushNamed(context, '/messages');
          } else if (index == 3) {
            Navigator.pushNamed(context, '/my-profile');
          }
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_filled), label: 'Home'),
          BottomNavigationBarItem(
            icon: Icon(Icons.search_rounded),
            label: 'Search',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.chat_bubble_outline),
            label: 'Messages',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

`

### lib/screens/student_detail_screen.dart
`dart
import 'package:flutter/material.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../theme/colors.dart';
import '../widgets/user_avatar.dart';

// Screen 5: User Profile / Student Detail Screen (4 of 5 Fully Functional Screens)
// Demonstrates: StatefulWidget, setState, ModalRoute settings arguments,
// showDatePicker, Record destructuring, Row, Column, Container, UserAvatar fallback,
// Buttons, Icons, and Navigation.
class StudentDetailScreen extends StatefulWidget {
  final bool isMyProfile;
  final Student? student;

  const StudentDetailScreen({
    super.key,
    this.isMyProfile = false,
    this.student,
  });

  @override
  State<StudentDetailScreen> createState() => _StudentDetailScreenState();
}

class _StudentDetailScreenState extends State<StudentDetailScreen> {
  bool _requestSent = false;
  DateTime? _scheduledDate;

  // Schedule Session with showDatePicker
  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppColors.primary,
              onPrimary: Colors.white,
              surface: Color(0xFF1B1942),
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() {
        _scheduledDate = picked;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Session planned for ${picked.day}/${picked.month}/${picked.year}',
          ),
        ),
      );
    }
  }

  // Toggle request sent state
  void _toggleRequest(Student student) {
    setState(() {
      _requestSent = !_requestSent;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.cardBg,
        content: Text(
          _requestSent
              ? 'Swap request sent to ${student.name}!'
              : 'Request cancelled',
          style: const TextStyle(color: AppColors.accentCyan),
        ),
        action: _requestSent
            ? SnackBarAction(
                label: "View Match",
                textColor: AppColors.accentPink,
                onPressed: () {
                  Navigator.pushNamed(context, '/match', arguments: student);
                },
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Dynamic student: If isMyProfile is true OR no argument is passed OR argument matches current user,
    // ALWAYS display the actively logged-in user dynamically!
    final studentArg =
        ModalRoute.of(context)?.settings.arguments as Student? ??
        widget.student;
    final isMe = widget.isMyProfile ||
        studentArg == null ||
        (studentArg.name.trim().toLowerCase() ==
            UserSession.currentUser.name.trim().toLowerCase());
    final student = isMe ? UserSession.currentUser : studentArg;

    final teachList = student.teachSkills.isNotEmpty
        ? student.teachSkills
        : [student.teaches, 'Web Development', 'UI/UX Design'];
    final learnList = student.learnSkills.isNotEmpty
        ? student.learnSkills
        : [student.wants, 'Graphic Design', 'Machine Learning'];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Top Cover Landscape Graphic with Back and Options Buttons
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Mountain sunset cover header
                Container(
                  height: 180,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    image: const DecorationImage(
                      image: AssetImage('assets/images/cover.jpg'),
                      fit: BoxFit.cover,
                    ),
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        AppColors.background.withValues(alpha: 0.9),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                  child: Stack(
                    children: [
                      // Subtle decorative mountain icon
                      Positioned(
                        right: 20,
                        bottom: 10,
                        child: Icon(
                          Icons.landscape_rounded,
                          size: 110,
                          color: Colors.white.withValues(alpha: 0.05),
                        ),
                      ),
                      // Top navigation bar icons
                      SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  shape: BoxShape.circle,
                                ),
                                child: IconButton(
                                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                                  onPressed: () => Navigator.pop(context),
                                ),
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  shape: BoxShape.circle,
                                ),
                                child: IconButton(
                                  icon: const Icon(Icons.more_vert, color: Colors.white),
                                  onPressed: () {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('Profile options')),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Center Glowing Avatar (half-overlapping cover) with Hero animation
                Positioned(
                  bottom: -46,
                  child: !isMe
                      ? Hero(
                          tag: 'student-avatar-${student.name}',
                          child: UserAvatar(
                            name: student.name,
                            image: student.image,
                            radius: 46,
                            showGlow: true,
                          ),
                        )
                      : UserAvatar(
                          name: student.name,
                          image: student.image,
                          radius: 46,
                          showGlow: true,
                        ),
                ),
              ],
            ),
            const SizedBox(height: 54),

            // Name & Department
            Text(
              student.name,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              student.department,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
              ),
            ),
            if (student.email.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                student.email,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.accentCyan,
                ),
              ),
            ],
            const SizedBox(height: 12),

            // Bio
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                student.bio,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Stats Counter Row: 5 Skills to Teach | 3 to Learn | 4.8 Rating
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: AppColors.glassBoxDecoration(radius: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildStatItem('${teachList.length}', 'Skills to Teach'),
                    Container(height: 30, width: 1, color: AppColors.cardBorder),
                    _buildStatItem('${learnList.length}', 'Skills to Learn'),
                    Container(height: 30, width: 1, color: AppColors.cardBorder),
                    _buildStatItem('${student.rating}', 'Rating'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),

            // Skills I Can Teach Section
            _buildSkillsSection(
              title: 'Skills I Can Teach',
              skills: teachList,
              color: AppColors.primary,
              showAdd: true,
            ),
            const SizedBox(height: 18),

            // Skills I Want to Learn Section
            _buildSkillsSection(
              title: 'Skills I Want to Learn',
              skills: learnList,
              color: AppColors.accentPink,
              showAdd: false,
            ),
            const SizedBox(height: 18),

            // Planned Session Date (if selected)
            if (_scheduledDate != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.accentCyan.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.accentCyan.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_month, color: AppColors.accentCyan, size: 20),
                      const SizedBox(width: 10),
                      Text(
                        'Session Scheduled: ${_scheduledDate!.day}/${_scheduledDate!.month}/${_scheduledDate!.year}',
                        style: const TextStyle(
                          color: AppColors.accentCyan,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 24),

            // Action Buttons: Edit Profile for currentUser, or Send Request & Schedule for others
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: isMe
                  ? Container(
                      width: double.infinity,
                      height: 52,
                      decoration: BoxDecoration(
                        gradient: AppColors.primaryGradient,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.4),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          await Navigator.pushNamed(context, '/edit-profile');
                          if (mounted) {
                            setState(() {});
                          }
                        },
                        icon: const Icon(Icons.edit_rounded, color: Colors.white, size: 18),
                        label: const Text(
                          'Edit Profile',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    )
                  : Row(
                      children: [
                        // Full-width Send Request Button
                        Expanded(
                          flex: 3,
                          child: Container(
                            height: 50,
                            decoration: BoxDecoration(
                              gradient: _requestSent ? null : AppColors.primaryGradient,
                              color: _requestSent ? const Color(0xFF23224B) : null,
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: _requestSent
                                  ? null
                                  : [
                                      BoxShadow(
                                        color: AppColors.primary.withValues(alpha: 0.4),
                                        blurRadius: 14,
                                      ),
                                    ],
                            ),
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: () => _toggleRequest(student),
                              child: Text(
                                _requestSent ? 'Request Pending ✓' : 'Send Request',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Schedule Date Button
                        Container(
                          height: 50,
                          width: 50,
                          decoration: BoxDecoration(
                            color: const Color(0x80161536),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          child: IconButton(
                            icon: const Icon(Icons.calendar_month_outlined, color: AppColors.accentCyan),
                            onPressed: _pickDate,
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  // Stat item column (e.g. 5 | Skills to Teach)
  Widget _buildStatItem(String value, String label) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  // Skills section with chips
  Widget _buildSkillsSection({
    required String title,
    required List<String> skills,
    required Color color,
    bool showAdd = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              if (showAdd)
                GestureDetector(
                  onTap: () {
                    Navigator.pushNamed(context, '/edit-profile');
                  },
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.add, color: color, size: 16),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: skills.map((skill) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color.withValues(alpha: 0.3)),
                ),
                child: Text(
                  skill,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

`

### lib/screens/add_skill_screen.dart
`dart
import 'package:flutter/material.dart';
import '../models/student.dart';
import '../theme/colors.dart';

// Add Skill Swapper Screen (Tasks 5 & 6)
// Demonstrates: StatefulWidget, GlobalKey<FormState>, Form validation with
// TextFormField validators (required, email format, numeric range 1.0 - 5.0),
// TextEditingController, and returning a new Student object via Navigator.pop(context, value).
class AddSkillScreen extends StatefulWidget {
  const AddSkillScreen({super.key});

  @override
  State<AddSkillScreen> createState() => _AddSkillScreenState();
}

class _AddSkillScreenState extends State<AddSkillScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _deptController = TextEditingController();
  final TextEditingController _teachesController = TextEditingController();
  final TextEditingController _wantsController = TextEditingController();
  final TextEditingController _ratingController = TextEditingController(
    text: '4.5',
  );
  final TextEditingController _bioController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _deptController.dispose();
    _teachesController.dispose();
    _wantsController.dispose();
    _ratingController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  void _submitForm() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final teaches = _teachesController.text.trim();
    final wants = _wantsController.text.trim();
    final rating = double.parse(_ratingController.text.trim());
    final bio = _bioController.text.trim();

    final newStudent = Student(
      name: _nameController.text.trim(),
      email: _emailController.text.trim(),
      department: _deptController.text.trim(),
      teaches: teaches,
      wants: wants,
      rating: rating,
      reviews: 1,
      teachSkills: [teaches],
      learnSkills: [wants],
      bio: bio.isEmpty
          ? 'Ready to teach $teaches and learn $wants on SkillSwap!'
          : bio,
      image: null,
    );

    // Task 5: Return new Student object back to the list screen
    Navigator.pop(context, newStudent);
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hintText,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hintText,
      labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
      hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
      prefixIcon: Icon(icon, color: AppColors.accentCyan, size: 20),
      filled: true,
      fillColor: const Color(0x80161536),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.cardBorder, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.8),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.8),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Add Skill Swapper',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: AppColors.glassBoxDecoration(radius: 16),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.person_add_alt_1_rounded,
                        color: AppColors.accentCyan,
                        size: 26,
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Add a student listing to the SkillSwap directory. All required fields are validated before saving.',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // 1. Required TextFormField: Student Full Name
                TextFormField(
                  controller: _nameController,
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Full Name *',
                    hintText: 'e.g. Bilal Hassan',
                    icon: Icons.person_outline,
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) {
                      return 'Full name is required';
                    }
                    if (text.length < 2) {
                      return 'Name must be at least 2 characters';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // 2. Email Format TextFormField: Student Email
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Student Email *',
                    hintText: 'e.g. bilal@university.edu',
                    icon: Icons.email_outlined,
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) {
                      return 'Student email is required';
                    }
                    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text)) {
                      return 'Enter a valid email address';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // 3. Required TextFormField: Department / Year
                TextFormField(
                  controller: _deptController,
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Department / Year *',
                    hintText: 'e.g. CS - 3rd Year',
                    icon: Icons.school_outlined,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Department is required';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // 4. Required TextFormField: Skill Taught
                TextFormField(
                  controller: _teachesController,
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Skill They Teach *',
                    hintText: 'e.g. Flutter, Python, Figma',
                    icon: Icons.lightbulb_outline,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter a skill they can teach';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // 5. Required TextFormField: Skill Wanted
                TextFormField(
                  controller: _wantsController,
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Skill They Want *',
                    hintText: 'e.g. UI/UX Design, Guitar',
                    icon: Icons.auto_awesome_outlined,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter a skill they want to learn';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // 6. Number Range TextFormField: Initial Rating (1.0 - 5.0)
                TextFormField(
                  controller: _ratingController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: const TextStyle(color: Colors.white),
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    label: 'Rating (1.0 - 5.0) *',
                    hintText: 'e.g. 4.8',
                    icon: Icons.star_outline_rounded,
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) {
                      return 'Rating is required';
                    }
                    final parsed = double.tryParse(text);
                    if (parsed == null) {
                      return 'Enter a valid number (e.g. 4.5)';
                    }
                    if (parsed < 1.0 || parsed > 5.0) {
                      return 'Rating must be between 1.0 and 5.0';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // Optional Bio
                TextFormField(
                  controller: _bioController,
                  maxLines: 3,
                  style: const TextStyle(color: Colors.white),
                  decoration: _fieldDecoration(
                    label: 'Short Bio (Optional)',
                    hintText: 'Share availability or learning goals...',
                    icon: Icons.notes_rounded,
                  ),
                ),
                const SizedBox(height: 24),

                // Submit Button
                Container(
                  width: double.infinity,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.4),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _submitForm,
                    icon: const Icon(
                      Icons.check_circle_outline_rounded,
                      color: Colors.white,
                    ),
                    label: const Text(
                      'Add to SkillSwap',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

`

### lib/screens/search_screen.dart
`dart
import 'package:flutter/material.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../theme/colors.dart';
import '../widgets/user_avatar.dart';

// Screen 4: Search & Explore Screen (3 of 5 Fully Functional Screens)
// Demonstrates: StatefulWidget, setState, ListView.builder, Sets, Maps,
// TextField with live search, Row, Column, Container, UserAvatar fallback,
// BottomNavigationBar, and Navigation.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String _selectedCategory = 'All';

  // Categories list
  final List<String> _categories = [
    'All',
    'Coding',
    'Design',
    'Languages',
    'Music',
    'Sports',
    'Academic',
    'Others',
  ];

  // Popular skills list
  final List<String> _popularSkills = [
    'Python',
    'JavaScript',
    'UI/UX Design',
    'Graphic Design',
    'Data Science',
    'English',
  ];

  // Student database
  final List<Student> _allStudents = [
    const Student(
      name: 'Sohail',
      department: 'CS - 3rd Year',
      teaches: 'Python',
      wants: 'Figma',
      rating: 4.8,
      reviews: 12,
      image: 'assets/images/student1.png',
      teachSkills: ['Python', 'Web Dev', 'Data Structures'],
      learnSkills: ['Figma', 'UI/UX Design'],
    ),
    const Student(
      name: 'Sara Ahmed',
      department: 'SE - 2nd Year',
      teaches: 'UI/UX Design',
      wants: 'Python',
      rating: 4.6,
      reviews: 8,
      image: 'assets/images/student4.png',
      teachSkills: ['Design', 'Figma', 'UI/UX'],
      learnSkills: ['Python', 'Dart'],
    ),
    const Student(
      name: 'Usman Tariq',
      department: 'CS - 4th Year',
      teaches: 'Data Science',
      wants: 'Web Dev',
      rating: 4.7,
      reviews: 10,
      image: 'assets/images/student3.png',
      teachSkills: ['ML', 'Data Science', 'Python'],
      learnSkills: ['Devops', 'Web Dev'],
    ),
    const Student(
      name: 'Zainab Farooq',
      department: 'BSE - 3rd Year',
      teaches: 'English',
      wants: 'Flutter',
      rating: 4.9,
      reviews: 15,
      image: null, // First letter 'Z' fallback!
      teachSkills: ['English', 'Communication'],
      learnSkills: ['Flutter', 'Coding'],
    ),
    const Student(
      name: 'Hamza Ali',
      department: 'BEE - 2nd Semester',
      teaches: 'Guitar',
      wants: 'Graphic Design',
      rating: 4.4,
      reviews: 6,
      image: null, // First letter 'H' fallback!
      teachSkills: ['Guitar', 'Music'],
      learnSkills: ['Graphic Design'],
    ),
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // Filter students based on query and category
  List<Student> get _filteredStudents {
    final myName = UserSession.currentUser.name.trim().toLowerCase();
    return _allStudents.where((student) {
      if (student.name.trim().toLowerCase() == myName) {
        return false;
      }
      final matchesQuery = _query.isEmpty ||
          student.name.toLowerCase().contains(_query) ||
          student.teaches.toLowerCase().contains(_query) ||
          student.wants.toLowerCase().contains(_query) ||
          student.teachSkills.any((s) => s.toLowerCase().contains(_query));

      final matchesCategory = _selectedCategory == 'All' ||
          student.category.toLowerCase() == _selectedCategory.toLowerCase();

      return matchesQuery && matchesCategory;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredStudents;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 14),

              // Search Input Bar with Filter Action Icon
              Container(
                decoration: BoxDecoration(
                  color: const Color(0x80161536),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: TextField(
                  controller: _searchController,
                  style: const TextStyle(color: Colors.white),
                  onChanged: (val) {
                    setState(() {
                      _query = val.trim().toLowerCase();
                    });
                  },
                  decoration: InputDecoration(
                    hintText: 'Search skills or categories...',
                    hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
                    prefixIcon: const Icon(Icons.search, color: AppColors.accentCyan, size: 20),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_query.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.close, color: AppColors.textMuted, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _query = '';
                              });
                            },
                          ),
                        Container(
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.tune_rounded,
                            color: AppColors.accentCyan,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Horizontal Category Filter Pills: [All], [Coding], [Design]...
              SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _categories.length,
                  separatorBuilder: (context, index) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final cat = _categories[index];
                    final isSelected = _selectedCategory == cat;
                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedCategory = cat;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          gradient: isSelected ? AppColors.primaryGradient : null,
                          color: isSelected ? null : const Color(0x80161536),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isSelected ? Colors.transparent : AppColors.cardBorder,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            cat,
                            style: TextStyle(
                              color: isSelected ? Colors.white : AppColors.textSecondary,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 22),

              // Popular Skills Section
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Popular Skills',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _query = '';
                        _selectedCategory = 'All';
                      });
                    },
                    child: const Text(
                      'See All',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.accentCyan,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Popular Skills Chips Wrap
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _popularSkills.map((skill) {
                  return GestureDetector(
                    onTap: () {
                      _searchController.text = skill;
                      setState(() {
                        _query = skill.toLowerCase();
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A193D),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        skill,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 22),

              // Available Students Section Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Available Students',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _query = '';
                        _searchController.clear();
                        _selectedCategory = 'All';
                      });
                    },
                    child: const Text(
                      'See All',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.accentCyan,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Available Students List
              if (filtered.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  alignment: Alignment.center,
                  child: Column(
                    children: [
                      Icon(Icons.search_off_rounded, color: AppColors.textMuted, size: 48),
                      const SizedBox(height: 12),
                      const Text(
                        'No students found matching your criteria',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
                      ),
                    ],
                  ),
                )
              else
                ...filtered.map((student) => _buildStudentSearchTile(student)),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
      // Bottom Navigation Bar
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  // Student Card specifically matching Screen 4 layout
  Widget _buildStudentSearchTile(Student student) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: AppColors.glassBoxDecoration(radius: 16),
      child: Row(
        children: [
          // Avatar with first-letter fallback
          UserAvatar(
            name: student.name,
            image: student.image,
            radius: 22,
            showGlow: true,
          ),
          const SizedBox(width: 12),
          // Student details
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  student.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  student.department,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 6),
                // Skills pills row & Rating (Flexible to prevent any horizontal overflow)
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: student.teachSkills.take(2).map((skill) => Container(
                                margin: const EdgeInsets.only(right: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  skill,
                                  style: const TextStyle(
                                    color: AppColors.accentCyan,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              )).toList(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.star, color: AppColors.accentGold, size: 13),
                    const SizedBox(width: 3),
                    Text(
                      '${student.rating} (${student.reviews})',
                      style: const TextStyle(
                        color: AppColors.accentGold,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Circular "+" Connect Button -> Navigates to Send Swap Request
          GestureDetector(
            onTap: () {
              Navigator.pushNamed(
                context,
                '/request',
                arguments: student,
              );
            },
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.4),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: const Icon(
                Icons.add,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Bottom Navigation Bar with Search selected
  Widget _buildBottomNav() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF100F29),
        border: Border(
          top: BorderSide(color: AppColors.cardBorder, width: 1),
        ),
      ),
      child: BottomNavigationBar(
        currentIndex: 1, // Search active
        backgroundColor: Colors.transparent,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: AppColors.primaryLight,
        unselectedItemColor: AppColors.textMuted,
        selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
        unselectedLabelStyle: const TextStyle(fontSize: 12),
        onTap: (index) {
          if (index == 0) {
            Navigator.pushReplacementNamed(context, '/home');
          } else if (index == 2) {
            Navigator.pushNamed(context, '/messages');
          } else if (index == 3) {
            Navigator.pushNamed(context, '/my-profile');
          }
        },
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.search_rounded),
            label: 'Search',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.chat_bubble_outline),
            label: 'Messages',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

`
