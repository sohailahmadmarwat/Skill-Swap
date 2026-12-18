import 'dart:async';

import 'package:flutter/material.dart';

import '../models/student.dart';
import '../models/user_session.dart';
import '../services/app_activity.dart';
import '../services/cloud_firestore_services.dart';
import '../services/push_notifications.dart';
import '../services/user_preferences.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';
import '../utils/student_search.dart';
import '../widgets/activity_listener.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/app_drawer.dart';
import '../widgets/count_badge.dart';
import '../widgets/notification_prompt.dart';
import '../widgets/student_card.dart';
import '../widgets/user_avatar.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.firestoreService});

  final CloudFirestoreService? firestoreService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _searchFieldKey = GlobalKey();
  final _scroll = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  late final CloudFirestoreService _service =
      widget.firestoreService ?? CloudFirestoreService();

  /// What the list is built from, updated only when one of them changes.
  late final Listenable _changes = Listenable.merge([
    UserPreferences.instance,
    PushNotifications.instance,
  ]);

  // The discover list, one page at a time.
  final List<Student> _students = [];
  bool _hasMore = true;
  bool _loadingPage = false;
  String? _pageError;

  // Searching and categories need everyone, because Firestore cannot search
  // inside text. Loaded only when used, then shared with the other screens.
  List<Student>? _everyone;
  bool _loadingEveryone = false;
  String? _everyoneError;

  bool _searching = false;
  String _query = '';
  Timer? _searchTimer;
  String? _category;

  static const _categories = <(String, IconData)>[
    ('Coding', Icons.code_rounded),
    ('Design', Icons.palette_outlined),
    ('Languages', Icons.language_rounded),
    ('Music', Icons.headphones_rounded),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(UserPreferences.instance.ensureLoaded());
    _searchFocus.addListener(_onSearchFocus);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ActivityListener.openPendingRoute(),
    );
    unawaited(_loadPage());
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _scroll.dispose();
    _searchFocus.dispose();
    _searchController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- loading

  bool _isOther(Student student) =>
      student.id != null &&
      student.id != UserSession.userId &&
      !UserPreferences.instance.isBlocked(student.id);

  Future<void> _loadPage({bool restart = false}) async {
    if (_loadingPage || (!_hasMore && !restart)) return;
    setState(() {
      _loadingPage = true;
      _pageError = null;
    });
    try {
      final page = await _service.getStudentPage(
        after: restart || _students.isEmpty ? null : _students.last,
      );
      if (!mounted) return;
      setState(() {
        if (restart) _students.clear();
        _students.addAll(page);
        _hasMore = page.length == CloudFirestoreService.studentPageSize;
      });
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _pageError = friendlyError(error, action: 'load students'),
      );
    } finally {
      if (mounted) setState(() => _loadingPage = false);
    }
  }

  Future<void> _loadEveryone({bool refresh = false}) async {
    if (_loadingEveryone) return;
    setState(() {
      _loadingEveryone = true;
      _everyoneError = null;
    });
    try {
      final students = await _service.getAllStudents(refresh: refresh);
      if (mounted) setState(() => _everyone = students);
    } catch (error) {
      if (mounted) {
        setState(
          () => _everyoneError = friendlyError(error, action: 'load students'),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingEveryone = false);
    }
  }

  Future<void> _refresh() => _searching || _category != null
      ? _loadEveryone(refresh: true)
      : _loadPage(restart: true);

  // ------------------------------------------------------- search, category

  void _onSearchFocus() {
    if (!_searchFocus.hasFocus || _searching) return;
    setState(() => _searching = true);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_loadEveryone());
  }

  void _onSearchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(searchDelay, () {
      if (mounted) setState(() => _query = normalizeSearch(value));
    });
  }

  void _closeSearch() {
    _searchTimer?.cancel();
    _searchController.clear();
    _searchFocus.unfocus();
    setState(() {
      _searching = false;
      _query = '';
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _toggleCategory(String category) {
    setState(() => _category = _category == category ? null : category);
    if (_category != null) unawaited(_loadEveryone());
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    final name = UserSession.currentUser.name.split(' ').first;
    return 'Good ${hour < 12
        ? 'morning'
        : hour < 17
        ? 'afternoon'
        : 'evening'}, $name';
  }

  bool get _needsSkills {
    final me = UserSession.currentUser;
    return teachingSkills(me).isEmpty && learningSkills(me).isEmpty;
  }

  Future<void> _openSkills() async {
    await Navigator.pushNamed(context, '/edit-profile');
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) => PopScope(
    // Back closes the search first.
    canPop: !_searching,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _closeSearch();
    },
    child: Scaffold(
      key: _scaffoldKey,
      drawer: const AppDrawer(currentRoute: '/home'),
      bottomNavigationBar: const AppBottomNav(current: 0),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListenableBuilder(
            listenable: _changes,
            builder: (context, _) => CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                _section(_header(), top: 8),
                if (!_searching) _section(_greetingText(), top: 16),
                SliverPadding(
                  key: const ValueKey('searchSection'),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  sliver: SliverToBoxAdapter(child: _searchField()),
                ),
                if (_searching)
                  ..._searchResults()
                else ...[
                  if (_needsSkills) _section(_onboarding()),
                  _section(_quickActions()),
                  _section(_categoryTiles()),
                  if (PushNotifications.instance.shouldSuggest)
                    const SliverToBoxAdapter(child: NotificationPrompt()),
                  _section(_discoverTitle()),
                  ..._discover(),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _section(Widget child, {double top = 24}) => SliverPadding(
    padding: EdgeInsets.fromLTRB(16, top, 16, 0),
    sliver: SliverToBoxAdapter(child: child),
  );

  Widget _title(String text) => Semantics(
    header: true,
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget _header() => Row(
    children: [
      IconButton(
        tooltip: 'Open navigation menu',
        icon: const Icon(Icons.menu_rounded, color: AppColors.textPrimary),
        onPressed: () => _scaffoldKey.currentState?.openDrawer(),
      ),
      const SizedBox(width: 4),
      Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(
          Icons.swap_horiz_rounded,
          color: AppColors.textPrimary,
          size: 20,
        ),
      ),
      const SizedBox(width: 10),
      const Expanded(
        child: Text(
          'SkillSwap',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      ListenableBuilder(
        listenable: AppActivity.instance,
        builder: (context, _) => IconButton(
          key: const ValueKey('homeNotificationsButton'),
          tooltip: 'Notifications',
          icon: CountBadge(
            AppActivity.instance.unreadNotifications,
            child: const Icon(
              Icons.notifications_outlined,
              color: AppColors.textPrimary,
            ),
          ),
          onPressed: () => Navigator.pushNamed(context, '/notifications'),
        ),
      ),
      const SizedBox(width: 4),
      Tooltip(
        message: 'My profile',
        child: UserAvatar(
          name: UserSession.currentUser.name,
          image: UserSession.currentUser.image,
          radius: 18,
          onTap: () async {
            await Navigator.pushNamed(context, '/my-profile');
            if (mounted) setState(() {});
          },
        ),
      ),
    ],
  );

  Widget _greetingText() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        _greeting,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: 22,
          fontWeight: FontWeight.bold,
        ),
      ),
      const Text(
        'What do you want to learn today?',
        style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
      ),
    ],
  );

  Widget _searchField() => TextField(
    key: _searchFieldKey,
    controller: _searchController,
    focusNode: _searchFocus,
    textInputAction: TextInputAction.search,
    style: const TextStyle(color: AppColors.textPrimary),
    onChanged: _onSearchChanged,
    decoration: InputDecoration(
      hintText: 'Search name, skill or category',
      prefixIcon: const Icon(Icons.search, color: AppColors.primary),
      suffixIcon: _searching
          ? IconButton(
              key: const ValueKey('closeSearchButton'),
              tooltip: 'Close search',
              icon: const Icon(Icons.close, color: AppColors.textSecondary),
              onPressed: _closeSearch,
            )
          : null,
    ),
  );

  Widget _onboarding() => Container(
    key: const ValueKey('homeOnboardingCard'),
    padding: const EdgeInsets.all(16),
    decoration: AppColors.card(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title('Complete your profile to get matches'),
        const SizedBox(height: 6),
        const Text(
          'Add at least one skill you can teach and one you want to learn.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _openSkills,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add your skills'),
          ),
        ),
      ],
    ),
  );

  Widget _quickActions() => ListenableBuilder(
    listenable: AppActivity.instance,
    builder: (context, _) => Row(
      children: [
        _tile(
          key: const ValueKey('homeQuickActionMatches'),
          label: 'Matches',
          icon: Icons.auto_awesome_outlined,
          onTap: () => Navigator.pushNamed(context, '/match'),
        ),
        const SizedBox(width: 8),
        _tile(
          key: const ValueKey('homeQuickActionRequests'),
          label: 'Requests',
          icon: Icons.swap_horiz_rounded,
          count: AppActivity.instance.pendingRequests,
          onTap: () => Navigator.pushNamed(context, '/swap-requests'),
        ),
        const SizedBox(width: 8),
        _tile(
          key: const ValueKey('homeQuickActionSessions'),
          label: 'Sessions',
          icon: Icons.event_available_outlined,
          onTap: () => Navigator.pushNamed(context, '/schedule'),
        ),
        const SizedBox(width: 8),
        _tile(
          key: const ValueKey('homeQuickActionSkills'),
          label: 'My Skills',
          icon: Icons.edit_outlined,
          onTap: _openSkills,
        ),
      ],
    ),
  );

  Widget _categoryTiles() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _title('Categories'),
      const SizedBox(height: 12),
      Row(
        children: [
          for (final (index, (name, icon)) in _categories.indexed) ...[
            if (index > 0) const SizedBox(width: 8),
            _tile(
              label: name,
              icon: icon,
              selected: _category == name,
              onTap: () => _toggleCategory(name),
            ),
          ],
        ],
      ),
    ],
  );

  Widget _tile({
    Key? key,
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    int count = 0,
    bool? selected,
  }) {
    final chosen = selected ?? false;
    final radius = BorderRadius.circular(AppColors.cardRadius);
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          key: key,
          color: chosen ? AppColors.sentBubble : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: chosen ? AppColors.accent : AppColors.border,
            ),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 2),
              child: Column(
                children: [
                  CountBadge(
                    count,
                    // The tick says the same as the colour.
                    child: Icon(
                      chosen ? Icons.check_rounded : icon,
                      color: chosen ? AppColors.accent : AppColors.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _discoverTitle() => Row(
    children: [
      Expanded(
        child: _title(
          _category == null
              ? 'Students to Discover'
              : 'Students who teach $_category',
        ),
      ),
      TextButton(
        onPressed: _category == null
            ? () => Navigator.pushNamed(context, '/search')
            : () => _toggleCategory(_category!),
        child: Text(_category == null ? 'See All' : 'Clear'),
      ),
    ],
  );

  List<Widget> _discover() {
    final category = _category;
    if (category != null) {
      final everyone = _everyone;
      if (everyone == null) return [_waitingForEveryone()];
      return _cards(
        everyone
            .where(_isOther)
            .where((student) => teachesCategory(student, category))
            .toList(),
        empty: 'No students teach this yet.',
      );
    }

    final students = _students.where(_isOther).toList();
    final waiting = _loadingPage || (_hasMore && _pageError == null);
    return [
      if (students.isNotEmpty || !waiting && _pageError == null)
        ..._cards(students, empty: 'No other students have joined yet.'),
      if (_pageError != null)
        SliverToBoxAdapter(child: _problem(_pageError!, _loadPage))
      else if (waiting)
        // Built only when it comes near the screen. A new key for each page
        // asks again while there is still room.
        SliverList.builder(
          itemCount: 1,
          itemBuilder: (_, _) =>
              _LoadMore(key: ValueKey(_students.length), onShown: _loadPage),
        ),
    ];
  }

  List<Widget> _searchResults() {
    final everyone = _everyone;
    if (everyone == null) return [_waitingForEveryone()];
    if (_query.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: _message(
            Icons.search_rounded,
            'Type a name, a skill or a category.',
          ),
        ),
      ];
    }
    final found =
        everyone
            .where(_isOther)
            .where((student) => matchesSearch(student, _query))
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    return _cards(found, empty: 'No students found');
  }

  Widget _waitingForEveryone() => SliverToBoxAdapter(
    child: _everyoneError != null
        ? _problem(_everyoneError!, _loadEveryone)
        : const _Spinner(),
  );

  List<Widget> _cards(List<Student> students, {required String empty}) => [
    if (students.isEmpty)
      SliverToBoxAdapter(child: _message(Icons.people_outline_rounded, empty))
    else
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        sliver: SliverList.builder(
          itemCount: students.length,
          itemBuilder: (context, index) {
            final student = students[index];
            return StudentCard(
              key: ValueKey(student.id),
              student: student,
              isFavorite: UserPreferences.instance.isFavorite(student.id),
              onFavoriteToggle: () => unawaited(
                UserPreferences.instance.toggleFavorite(student.id!),
              ),
            );
          },
        ),
      ),
  ];

  Widget _message(IconData icon, String text) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
    child: Column(
      children: [
        Icon(icon, color: AppColors.textSecondary, size: 40),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textSecondary),
        ),
      ],
    ),
  );

  Widget _problem(String text, Future<void> Function() retry) => Column(
    children: [
      _message(Icons.cloud_off_rounded, text),
      OutlinedButton.icon(
        onPressed: retry,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('Retry'),
      ),
    ],
  );
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 36),
    child: Center(child: CircularProgressIndicator()),
  );
}

/// Asks for the next page as soon as it is built.
class _LoadMore extends StatefulWidget {
  const _LoadMore({super.key, required this.onShown});

  final Future<void> Function() onShown;

  @override
  State<_LoadMore> createState() => _LoadMoreState();
}

class _LoadMoreState extends State<_LoadMore> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.onShown());
    });
  }

  @override
  Widget build(BuildContext context) => const _Spinner();
}
