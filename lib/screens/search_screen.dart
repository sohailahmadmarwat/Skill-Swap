import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import '../models/student.dart';
import '../models/user_session.dart';
import '../services/cloud_firestore_services.dart';
import '../services/user_preferences.dart';
import '../theme/colors.dart';
import '../utils/student_search.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/student_card.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    this.firestoreService,
    this.profilesStreamFactory,
  });

  final CloudFirestoreService? firestoreService;
  final Stream<List<Student>> Function()? profilesStreamFactory;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final List<Student> _students = [];
  StreamSubscription<List<Student>>? _profilesSubscription;
  Completer<void>? _refreshCompleter;
  CloudFirestoreService? _firestoreService;
  Timer? _searchTimer;
  String _query = '';
  String _selectedCategory = 'All';
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _loadError;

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

  final UserPreferences _prefs = UserPreferences.instance;

  @override
  void dispose() {
    _searchTimer?.cancel();
    _prefs.removeListener(_onPreferencesChanged);
    unawaited(_profilesSubscription?.cancel());
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _prefs.addListener(_onPreferencesChanged);
    unawaited(_prefs.ensureLoaded());
    _subscribeToProfiles();
  }

  void _onPreferencesChanged() {
    if (mounted) setState(() {});
  }

  bool get _hasActiveFilter => _query.isNotEmpty || _selectedCategory != 'All';

  void _applySearch(String query, {String? category}) {
    _searchTimer?.cancel();
    _searchController.text = query;
    _searchController.selection = TextSelection.collapsed(offset: query.length);
    setState(() {
      _query = normalizeSearch(query);
      if (category != null) _selectedCategory = category;
    });
    unawaited(_prefs.addRecentSearch(query));
  }

  void _clearFilters() {
    _searchTimer?.cancel();
    _searchController.clear();
    setState(() {
      _query = '';
      _selectedCategory = 'All';
    });
  }

  void _showSnack(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  Future<void> _saveCurrentFilter() async {
    final filter = SavedFilter(
      query: _searchController.text.trim(),
      category: _selectedCategory,
    );
    final saved = await _prefs.saveFilter(filter);
    if (!mounted) return;
    _showSnack(
      saved
          ? 'Filter saved: ${filter.label}. Find it under Saved filters.'
          : 'This filter is already saved.',
    );
  }

  Future<void> _deleteSavedFilter(SavedFilter filter) async {
    final index = await _prefs.removeFilter(filter);
    if (!mounted) return;
    _showSnack(
      'Removed saved filter ${filter.label}.',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => _prefs.insertFilter(index, filter),
      ),
    );
  }

  Future<void> _clearRecentSearches() async {
    final previous = _prefs.recentSearches;
    await _prefs.clearRecentSearches();
    if (!mounted) return;
    _showSnack(
      'Recent searches cleared.',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => _prefs.restoreRecentSearches(previous),
      ),
    );
  }

  Stream<List<Student>> _createProfilesStream() {
    final streamFactory = widget.profilesStreamFactory;
    if (streamFactory != null) return streamFactory();

    final service =
        widget.firestoreService ??
        (_firestoreService ??= CloudFirestoreService());
    return Stream.fromFuture(service.getAllStudents(refresh: _isRefreshing));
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
        'unauthenticated' => 'Sign in again to search student profiles.',
        'unavailable' || 'network-request-failed' =>
          'Student search is temporarily unavailable. Check your connection and retry.',
        _ => 'Could not load student profiles (${error.code}). Please retry.',
      };
    }
    if (error is FormatException) {
      return 'A student profile contains invalid data. Please retry later.';
    }
    return 'Could not load student profiles. Check your connection and retry.';
  }

  Future<void> _refreshProfiles() async {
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

  List<Student> get _otherStudents {
    final currentUid = UserSession.userId;
    final students = _students
        .where(
          (student) =>
              student.id != null &&
              (currentUid == null || student.id != currentUid) &&
              !_prefs.isBlocked(student.id),
        )
        .toList();
    students.sort(
      (first, second) =>
          first.name.toLowerCase().compareTo(second.name.toLowerCase()),
    );
    return students;
  }

  List<String> get _popularSkills {
    final skillCounts = <String, int>{};
    final skillLabels = <String, String>{};

    for (final student in _otherStudents) {
      final skills = <String>{
        ...teachingSkills(student),
        ...learningSkills(student),
      };
      final normalizedSkills = <String>{};
      for (final skill in skills) {
        final key = normalizeSearch(skill);
        if (key.isEmpty || !normalizedSkills.add(key)) continue;
        skillLabels.putIfAbsent(key, () => skill.trim());
        skillCounts.update(key, (count) => count + 1, ifAbsent: () => 1);
      }
    }

    final keys = skillCounts.keys.toList()
      ..sort((first, second) {
        final byCount = skillCounts[second]!.compareTo(skillCounts[first]!);
        return byCount != 0
            ? byCount
            : skillLabels[first]!.compareTo(skillLabels[second]!);
      });
    return keys.take(6).map((key) => skillLabels[key]!).toList();
  }

  // Recognition over recall: skills the user wants to learn come first,
  // followed by the most popular skills on the platform.
  List<String> get _suggestedSkills {
    final suggestions = <String>[];
    final seen = <String>{};
    for (final skill in [
      ...UserSession.currentUser.learnSkills,
      ..._popularSkills,
    ]) {
      final key = normalizeSearch(skill);
      if (key.isEmpty || !seen.add(key)) continue;
      suggestions.add(skill.trim());
    }
    return suggestions.take(8).toList();
  }

  // Filter real profiles by query and the selected teaching-skill category.
  List<Student> get _filteredStudents {
    return _otherStudents
        .where(
          (student) =>
              matchesSearch(student, _query) &&
              (_selectedCategory == 'All' ||
                  teachesCategory(student, _selectedCategory)),
        )
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredStudents;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshProfiles,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                // While searching, the results come straight after the search bar.
                if (_query.isEmpty) ...[
                  const Text(
                    'Explore Students & Skills',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Find someone by name, skill or category.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Search Input Bar
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: TextField(
                    key: const ValueKey('student-search-input'),
                    controller: _searchController,
                    style: const TextStyle(color: AppColors.textPrimary),
                    textInputAction: TextInputAction.search,
                    onChanged: (value) {
                      _searchTimer?.cancel();
                      _searchTimer = Timer(searchDelay, () {
                        if (mounted) {
                          setState(() => _query = normalizeSearch(value));
                        }
                      });
                    },
                    onSubmitted: (value) =>
                        unawaited(_prefs.addRecentSearch(value)),
                    decoration: InputDecoration(
                      labelText: 'Search students',
                      hintText: 'Name, skill or category',
                      filled: false,
                      hintStyle: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                      prefixIcon: const Icon(
                        Icons.search,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      suffixIcon: _hasActiveFilter
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  key: const ValueKey('saveFilterButton'),
                                  tooltip: 'Save this filter',
                                  icon: const Icon(
                                    Icons.bookmark_add_outlined,
                                    color: AppColors.primary,
                                    size: 20,
                                  ),
                                  onPressed: _saveCurrentFilter,
                                ),
                                IconButton(
                                  tooltip: 'Clear search and filters',
                                  icon: const Icon(
                                    Icons.close,
                                    color: AppColors.textSecondary,
                                    size: 20,
                                  ),
                                  onPressed: _clearFilters,
                                ),
                              ],
                            )
                          : null,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Category filter pills (48dp tall; selection shown by a
                // check icon + bold text, not colour alone)
                SizedBox(
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _categories.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final cat = _categories[index];
                      final isSelected = _selectedCategory == cat;
                      void select() => setState(() => _selectedCategory = cat);
                      return Semantics(
                        button: true,
                        onTap: select,
                        selected: isSelected,
                        label: 'Category $cat',
                        excludeSemantics: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(24),
                          onTap: select,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 48),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.surface,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: isSelected
                                    ? Colors.transparent
                                    : AppColors.border,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isSelected) ...[
                                  const Icon(
                                    Icons.check_rounded,
                                    color: AppColors.textPrimary,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  cat,
                                  style: TextStyle(
                                    color: isSelected
                                        ? AppColors.textPrimary
                                        : AppColors.textSecondary,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 18),

                // Saved filters (one-tap re-apply)
                if (_query.isEmpty && _prefs.savedFilters.isNotEmpty) ...[
                  _sectionHeader('Saved filters'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final filter in _prefs.savedFilters)
                        InputChip(
                          key: ValueKey('savedFilter-${filter.encode()}'),
                          avatar: const Icon(
                            Icons.bookmark_rounded,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          label: Text(filter.label),
                          onPressed: () => _applySearch(
                            filter.query,
                            category: filter.category,
                          ),
                          deleteButtonTooltipMessage: 'Remove saved filter',
                          onDeleted: () => _deleteSavedFilter(filter),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                // Recent searches (recognition over recall)
                if (_query.isEmpty && _prefs.recentSearches.isNotEmpty) ...[
                  _sectionHeader(
                    'Recent searches',
                    trailing: TextButton(
                      onPressed: _clearRecentSearches,
                      child: const Text('Clear'),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final recent in _prefs.recentSearches)
                        ActionChip(
                          key: ValueKey('recentSearch-$recent'),
                          avatar: const Icon(
                            Icons.history_rounded,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                          label: Text(recent),
                          tooltip: 'Search for $recent again',
                          onPressed: () => _applySearch(recent),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                // Suggested skills
                if (_query.isEmpty) ...[
                  _sectionHeader('Suggested skills'),
                  if (_suggestedSkills.isEmpty)
                    const Text(
                      'Skill suggestions will appear here when profiles are available.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: _suggestedSkills
                          .map(
                            (skill) => ActionChip(
                              avatar: const Icon(
                                Icons.lightbulb_outline_rounded,
                                size: 16,
                                color: AppColors.accent,
                              ),
                              label: Text(skill),
                              tooltip: 'Find students who know $skill',
                              onPressed: () => _applySearch(skill),
                            ),
                          )
                          .toList(),
                    ),
                  const SizedBox(height: 18),
                ],

                // Results header with live count (system status)
                _sectionHeader(
                  _hasActiveFilter
                      ? 'Results (${filtered.length})'
                      : 'Available Students (${filtered.length})',
                ),
                const SizedBox(height: 4),

                // Available Students List
                if (_loadError != null) _buildErrorNotice(),
                if (_isLoading && _students.isEmpty)
                  _buildLoadingNotice()
                else if (_loadError == null && filtered.isEmpty)
                  _buildEmptyState()
                else if (filtered.isNotEmpty)
                  ...filtered.map(
                    (student) => StudentCard(
                      key: ValueKey('search-result-${student.id}'),
                      student: student,
                      onOpen: () => unawaited(
                        _prefs.addRecentSearch(_searchController.text),
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
      // Bottom Navigation Bar
      bottomNavigationBar: const AppBottomNav(current: 1),
    );
  }

  Widget _sectionHeader(String title, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );

  Widget _buildLoadingNotice() => const Padding(
    padding: EdgeInsets.symmetric(vertical: 36),
    child: Center(child: CircularProgressIndicator(color: AppColors.accent)),
  );

  Widget _buildErrorNotice() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Column(
      children: [
        Text(
          _loadError!,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _refreshProfiles,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
        ),
      ],
    ),
  );

  Widget _buildEmptyState() {
    final noProfiles = _otherStudents.isEmpty;
    final hasFilters = _hasActiveFilter;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          const Icon(
            Icons.search_off_rounded,
            color: AppColors.textSecondary,
            size: 48,
          ),
          const SizedBox(height: 12),
          Text(
            noProfiles
                ? 'No other students have joined yet. Pull down to refresh.'
                : 'No students found. Try a shorter word or another category.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
            ),
          ),
          if (hasFilters) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: _clearFilters,
              child: const Text('Clear search and filters'),
            ),
          ],
          TextButton.icon(
            onPressed: _refreshProfiles,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Refresh profiles'),
          ),
        ],
      ),
    );
  }
}
