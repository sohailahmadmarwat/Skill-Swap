import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../services/cloud_firestore_services.dart';
import '../services/push_notifications.dart';
import '../services/user_preferences.dart';
import '../widgets/activity_listener.dart';
import '../widgets/notification_prompt.dart';
import '../theme/colors.dart';
import '../widgets/help_center.dart';
import '../widgets/app_drawer.dart';
import '../widgets/student_card.dart';
import '../widgets/user_avatar.dart';
import '../widgets/tap_area.dart';

// Screen 3: Home Screen (2 of 5 Fully Functional Screens)
// Demonstrates: StatefulWidget, setState, Dynamic Greetings based on DateTime,
// ListView.builder, Sets, Maps, Conditional operators, Card, ListTile,
// UserAvatar with first-letter fallback, BottomNavigationBar, and Navigation.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.firestoreService,
    this.profilesStreamFactory,
  });

  final CloudFirestoreService? firestoreService;
  final Stream<List<Student>> Function()? profilesStreamFactory;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  // Active Bottom Navigation tab index
  int _currentTabIndex = 0;

  // Selected Category filter using Dart Sets (prevents duplicates)
  final Set<String> _selectedCategories = {};

  // Search query controller & state
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  // Master list of students
  final List<Student> _students = [];
  StreamSubscription<List<Student>>? _profilesSubscription;
  Completer<void>? _refreshCompleter;
  CloudFirestoreService? _firestoreService;
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _loadError;

  void _onBlockedListChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    UserPreferences.instance.addListener(_onBlockedListChanged);
    unawaited(UserPreferences.instance.ensureLoaded());
    PushNotifications.instance.addListener(_onBlockedListChanged);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ActivityListener.openPendingRoute(),
    );
    _subscribeToProfiles();
  }

  @override
  void dispose() {
    PushNotifications.instance.removeListener(_onBlockedListChanged);
    UserPreferences.instance.removeListener(_onBlockedListChanged);
    unawaited(_profilesSubscription?.cancel());
    _searchController.dispose();
    super.dispose();
  }

  Stream<List<Student>> _createProfilesStream() {
    final streamFactory = widget.profilesStreamFactory;
    if (streamFactory != null) return streamFactory();

    final service =
        widget.firestoreService ??
        (_firestoreService ??= CloudFirestoreService());
    return service.watchPublicProfiles();
  }

  void _subscribeToProfiles() {
    _profilesSubscription = _createProfilesStream().listen(
      (students) {
        if (!mounted) return;
        setState(() {
          _students
            ..clear()
            ..addAll(students);
          _isLoading = false;
          _loadError = null;
        });
        _completeRefresh();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _loadError = _profileErrorMessage(error);
        });
        _completeRefresh();
      },
    );
  }

  void _cancelProfilesSubscription() {
    final subscription = _profilesSubscription;
    _profilesSubscription = null;
    if (subscription == null) return;

    unawaited(
      subscription.cancel().catchError((Object error, StackTrace stackTrace) {
        debugPrint('Could not cancel the previous profile listener: $error');
      }),
    );
  }

  void _completeRefresh() {
    final completer = _refreshCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  String _profileErrorMessage(Object error) {
    if (error is FirebaseException) {
      return switch (error.code) {
        'permission-denied' ||
        'unauthenticated' => 'Sign in again to discover student profiles.',
        'unavailable' || 'network-request-failed' =>
          'Student discovery is temporarily unavailable. Check your connection and retry.',
        _ => 'Could not load student profiles (${error.code}). Please retry.',
      };
    }
    if (error is FormatException) {
      return 'A student profile contains invalid data. Please retry later.';
    }
    return 'Could not load student profiles. Check your connection and retry.';
  }

  Future<void> _refreshStudents() async {
    if (_isRefreshing) return;

    final completer = Completer<void>();
    _refreshCompleter = completer;
    setState(() {
      _isRefreshing = true;
      _loadError = null;
      _isLoading = _students.isEmpty;
    });

    try {
      _cancelProfilesSubscription();
      if (!mounted) return;
      _subscribeToProfiles();
      await completer.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          if (!mounted) return;
          setState(() {
            _isLoading = false;
            _loadError =
                'Refreshing student profiles timed out. Check your connection and retry.';
          });
        },
      );
    } finally {
      _refreshCompleter = null;
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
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

  List<Student> get _otherStudents {
    final currentUid = UserSession.userId;
    final students = _students
        .where(
          (student) =>
              student.id != null &&
              (currentUid == null || student.id != currentUid) &&
              !UserPreferences.instance.isBlocked(student.id),
        )
        .toList();
    students.sort(
      (first, second) =>
          first.name.toLowerCase().compareTo(second.name.toLowerCase()),
    );
    return students;
  }

  List<Student> get _filteredStudents {
    return _otherStudents
        .where((student) {
          final searchableValues = [
            student.name,
            student.department,
            student.teaches,
            student.wants,
            student.category,
            ...student.teachSkills,
            ...student.learnSkills,
          ];
          final matchesQuery =
              _searchQuery.isEmpty ||
              searchableValues.any(
                (value) => value.toLowerCase().contains(_searchQuery),
              );
          final categories = {
            categoryOf(student.teaches),
            ...student.teachSkills.map(categoryOf),
          };
          final matchesCategory =
              _selectedCategories.isEmpty ||
              categories.any(_selectedCategories.contains);
          return matchesQuery && matchesCategory;
        })
        .toList(growable: false);
  }

  void _toggleFavorite(Student student) {
    final uid = student.id;
    if (uid == null) return;
    unawaited(UserPreferences.instance.toggleFavorite(uid));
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

  // Interactive notifications & quick-activity modal sheet
  void _showNotificationsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF131230),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Activity & Updates',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Jump directly to your live swap requests, chats, and sessions.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                const Divider(color: AppColors.cardBorder),
                ListTile(
                  leading: const Icon(
                    Icons.swap_horiz_rounded,
                    color: AppColors.accentCyan,
                  ),
                  title: const Text(
                    'Swap Requests',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: const Text(
                    'Review incoming requests or check your sent requests',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textSecondary,
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.pushNamed(context, '/swap-requests');
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.event_available_outlined,
                    color: AppColors.accentPink,
                  ),
                  title: const Text(
                    'Upcoming Sessions',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: const Text(
                    'See scheduled skill-swap sessions or rate completed ones',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textSecondary,
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.pushNamed(context, '/schedule');
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.chat_bubble_outline_rounded,
                    color: AppColors.accentGold,
                  ),
                  title: const Text(
                    'Messages',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: const Text(
                    'Chat with accepted skill-swap partners',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textSecondary,
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.pushNamed(context, '/messages');
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Step-by-step guide modal for new users of all ages
  void _showHowItWorksSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF131230),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.help_outline_rounded,
                      color: AppColors.accentCyan,
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'How SkillSwap Works',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close guide',
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Exchange knowledge in 3 simple steps — no money needed:',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 16),
                _buildGuideStep(
                  number: '1',
                  title: 'Add your skills',
                  description:
                      'Open "My Skills" and list at least one skill you can teach and one skill you want to learn.',
                  color: AppColors.accentCyan,
                ),
                const SizedBox(height: 12),
                _buildGuideStep(
                  number: '2',
                  title: 'Find a match & send a request',
                  description:
                      'Tap "Matches" or any student card to view their profile, then tap "Send Request".',
                  color: AppColors.accentGold,
                ),
                const SizedBox(height: 12),
                _buildGuideStep(
                  number: '3',
                  title: 'Accept, chat, schedule & rate',
                  description:
                      'Once a request is accepted, live chat and session scheduling unlock automatically.',
                  color: AppColors.accentPink,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const ValueKey('homeFaqButton'),
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      showHelpCenter(context);
                    },
                    icon: const Icon(Icons.quiz_outlined, size: 18),
                    label: const Text('Read FAQs & safety tips'),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          Navigator.pushNamed(context, '/edit-profile');
                        },
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('My Skills'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          Navigator.pushNamed(context, '/match');
                        },
                        icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                        label: const Text('Find Matches'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGuideStep({
    required String number,
    required String title,
    required String description,
    required Color color,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            shape: BoxShape.circle,
            border: Border.all(color: color),
          ),
          alignment: Alignment.center,
          child: Text(
            number,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                description,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleStudents = _filteredStudents;
    final showStatus =
        _loadError != null ||
        (_isLoading && _students.isEmpty) ||
        visibleStudents.isEmpty;
    final statusCount = showStatus ? 1 : 0;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Colors.transparent,
      drawer: const AppDrawer(currentRoute: '/home'),
      // Safe Area Body
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshStudents,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: visibleStudents.length + 1 + statusCount,
            itemBuilder: (context, index) {
              if (index == 0) {
                final header = _buildDashboardHeader(
                  students: _otherStudents,
                  visibleCount: visibleStudents.length,
                );
                if (!PushNotifications.instance.shouldSuggest) return header;
                return Column(children: [header, const NotificationPrompt()]);
              }
              if (showStatus && index == 1) {
                return _buildProfileStatus();
              }

              final student = visibleStudents[index - 1 - statusCount];
              return StudentCard(
                key: ValueKey(student.id),
                student: student,
                isFavorite: UserPreferences.instance.isFavorite(student.id),
                onFavoriteToggle: () => _toggleFavorite(student),
              );
            },
          ),
        ),
      ),
      // Bottom Navigation Bar with dark neon styling
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _buildProfileStatus() {
    final error = _loadError;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          children: [
            Text(
              error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _refreshStudents,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (_isLoading && _students.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.accentCyan),
        ),
      );
    }

    final hasNoOtherStudents = _otherStudents.isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: Column(
        children: [
          Text(
            hasNoOtherStudents
                ? 'No other students have joined yet.'
                : 'No students match your search or filters.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          if (!hasNoOtherStudents &&
              (_searchQuery.isNotEmpty || _selectedCategories.isNotEmpty)) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                _searchController.clear();
                setState(() {
                  _searchQuery = '';
                  _selectedCategories.clear();
                });
              },
              child: const Text('Clear filters'),
            ),
          ],
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _refreshStudents,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Refresh'),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardHeader({
    required List<Student> students,
    required int visibleCount,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),

          // Top Bar: Menu, App title, Notification Bell, User Avatar
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Menu button + Logo & App Name
              Row(
                children: [
                  IconButton(
                    tooltip: 'Open navigation menu',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 38,
                      minHeight: 38,
                    ),
                    icon: const Icon(
                      Icons.menu_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                    onPressed: () {
                      _scaffoldKey.currentState?.openDrawer();
                    },
                  ),
                  const SizedBox(width: 6),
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
              // Help Guide, Notification Bell & User Avatar
              Row(
                children: [
                  IconButton(
                    key: const ValueKey('homeHelpButton'),
                    tooltip: 'How SkillSwap works',
                    icon: const Icon(
                      Icons.help_outline_rounded,
                      color: AppColors.accentCyan,
                      size: 24,
                    ),
                    onPressed: _showHowItWorksSheet,
                  ),
                  IconButton(
                    tooltip: 'Activity & updates',
                    icon: const Icon(
                      Icons.notifications_outlined,
                      color: Colors.white,
                      size: 24,
                    ),
                    onPressed: _showNotificationsSheet,
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Open profile menu',
                    child: UserAvatar(
                      name: UserSession.currentUser.name,
                      image: UserSession.currentUser.image,
                      radius: 18,
                      showGlow: true,
                      onTap: () {
                        _scaffoldKey.currentState?.openDrawer();
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),

          if (UserSession.currentUser.teachSkills.isEmpty &&
              UserSession.currentUser.learnSkills.isEmpty &&
              UserSession.currentUser.teaches.trim().isEmpty &&
              UserSession.currentUser.wants.trim().isEmpty) ...[
            Container(
              key: const ValueKey('homeOnboardingCard'),
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: AppColors.glassBoxDecoration(radius: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.auto_awesome,
                        color: AppColors.accentCyan,
                        size: 20,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Complete your profile to get matches',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Add at least one skill you can teach and one you want to learn so SkillSwap can match you with peers.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        await Navigator.pushNamed(context, '/edit-profile');
                        if (mounted) setState(() {});
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add your skills to get matches'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Dynamic Greeting Header based on DateTime.now().hour and logged-in user
          Text(
            '${_getDynamicGreeting()}, ${UserSession.currentUser.name.split(' ').first} 👋',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'What skill do you want to learn today?',
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),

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
            padding: const EdgeInsets.all(14),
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
                  borderRadius: BorderRadius.circular(14),
                  child: Image.asset(
                    'assets/images/highfive.jpg',
                    width: 72,
                    height: 72,
                    fit: BoxFit.cover,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Quick Actions Bar for immediate new-user discoverability
          Row(
            children: [
              _buildQuickActionButton(
                key: const ValueKey('homeQuickActionMatches'),
                label: 'Matches',
                icon: Icons.auto_awesome_outlined,
                color: AppColors.accentGold,
                onTap: () => Navigator.pushNamed(context, '/match'),
              ),
              const SizedBox(width: 8),
              _buildQuickActionButton(
                key: const ValueKey('homeQuickActionRequests'),
                label: 'Requests',
                icon: Icons.swap_horiz_rounded,
                color: AppColors.accentCyan,
                onTap: () => Navigator.pushNamed(context, '/swap-requests'),
              ),
              const SizedBox(width: 8),
              _buildQuickActionButton(
                key: const ValueKey('homeQuickActionSessions'),
                label: 'Sessions',
                icon: Icons.event_available_outlined,
                color: AppColors.accentPink,
                onTap: () => Navigator.pushNamed(context, '/schedule'),
              ),
              const SizedBox(width: 8),
              _buildQuickActionButton(
                key: const ValueKey('homeQuickActionSkills'),
                label: 'My Skills',
                icon: Icons.edit_outlined,
                color: AppColors.primaryLight,
                onTap: () async {
                  await Navigator.pushNamed(context, '/edit-profile');
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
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
                behavior: HitTestBehavior.opaque,
                child: const TapArea(
                  child: Text(
                    'See All',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.accentCyan,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),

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

          // Section 2: Students to Discover
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Students to Discover',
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
                behavior: HitTestBehavior.opaque,
                child: const TapArea(
                  child: Text(
                    'See All',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.accentCyan,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          _buildFeaturedStudent(students),
          const SizedBox(height: 14),

          // Section 3: Available Students Title
          Text(
            _selectedCategories.isEmpty
                ? 'All Skill Swappers ($visibleCount)'
                : 'Filtered: ${_selectedCategories.first} ($visibleCount)',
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

  Widget _buildFeaturedStudent(List<Student> students) {
    if (students.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: AppColors.glassBoxDecoration(radius: 16),
        child: Text(
          _loadError != null
              ? 'Student profiles could not be loaded.'
              : _isLoading
              ? 'Loading student profiles...'
              : 'No students to discover yet.',
          style: const TextStyle(color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
      );
    }

    final student = students.first;
    final skills = {...student.teachSkills, ...student.learnSkills}.take(3);
    final teachingSkills = student.teachSkills.isNotEmpty
        ? student.teachSkills.join(', ')
        : student.teaches;
    final learningSkills = student.learnSkills.isNotEmpty
        ? student.learnSkills.join(', ')
        : student.wants;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppColors.glassBoxDecoration(radius: 16),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => Navigator.pushNamed(
              context,
              '/student-detail',
              arguments: student,
            ),
            child: UserAvatar(
              name: student.name,
              image: student.image,
              radius: 24,
              showGlow: true,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: () => Navigator.pushNamed(
                context,
                '/student-detail',
                arguments: student,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    student.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    student.department,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Teaches: $teachingSkills\nWants: $learningSkills',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: skills
                        .map((skill) => _buildHashTag('#$skill'))
                        .toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () =>
                Navigator.pushNamed(context, '/request', arguments: student),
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
    );
  }

  Widget _buildQuickActionButton({
    required Key key,
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            decoration: BoxDecoration(
              color: const Color(0x80161536),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withValues(alpha: 0.35)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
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
          if (index == 0) {
            setState(() => _currentTabIndex = 0);
          } else if (index == 1) {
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
