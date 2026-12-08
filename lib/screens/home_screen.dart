import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../widgets/app_drawer.dart';
import '../widgets/student_card.dart';
import '../widgets/user_avatar.dart';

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
  final Set<String> _favorites = {};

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

  @override
  void initState() {
    super.initState();
    _subscribeToProfiles();
  }

  @override
  void dispose() {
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
              (currentUid == null || student.id != currentUid),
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
    setState(() {
      if (!_favorites.add(uid)) _favorites.remove(uid);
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
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF131230),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return const Padding(
          padding: EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Notifications',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Divider(color: AppColors.cardBorder),
              Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No new notifications',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ),
            ],
          ),
        );
      },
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
                return _buildDashboardHeader(
                  students: _otherStudents,
                  visibleCount: visibleStudents.length,
                );
              }
              if (showStatus && index == 1) {
                return _buildProfileStatus();
              }

              final student = visibleStudents[index - 1 - statusCount];
              return StudentCard(
                key: ValueKey(student.id),
                student: student,
                isFavorite: _favorites.contains(student.id),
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
          if (UserSession.currentUser.teachSkills.isEmpty &&
              UserSession.currentUser.learnSkills.isEmpty &&
              UserSession.currentUser.teaches.trim().isEmpty &&
              UserSession.currentUser.wants.trim().isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/edit-profile'),
                icon: const Icon(Icons.add),
                label: const Text('Add your skills to get matches'),
              ),
            ),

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
                  IconButton(
                    icon: const Icon(
                      Icons.notifications_outlined,
                      color: Colors.white,
                      size: 24,
                    ),
                    onPressed: _showNotificationsSheet,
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
          _buildFeaturedStudent(students),
          const SizedBox(height: 20),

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
