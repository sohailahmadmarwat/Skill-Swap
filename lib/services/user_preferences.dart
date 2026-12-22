import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_session.dart';
import 'cloud_firestore_services.dart';

/// A saved Search filter (query + category) the user can re-apply in one tap.
@immutable
class SavedFilter {
  const SavedFilter({required this.query, required this.category});

  final String query;
  final String category;

  String get label {
    final parts = [
      if (query.trim().isNotEmpty) '"${query.trim()}"',
      if (category != 'All') category,
    ];
    return parts.isEmpty ? 'All students' : parts.join(' · ');
  }

  String encode() => '$category\u0001$query';

  static SavedFilter? decode(String value) {
    final index = value.indexOf('\u0001');
    if (index < 0) return null;
    return SavedFilter(
      category: value.substring(0, index),
      query: value.substring(index + 1),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SavedFilter &&
      other.query.trim().toLowerCase() == query.trim().toLowerCase() &&
      other.category == category;

  @override
  int get hashCode => Object.hash(query.trim().toLowerCase(), category);
}

/// Per-account preferences. Recent searches, saved filters and favourites stay
/// on this device. Blocked students are stored in Firestore, where security
/// rules enforce them, and cached here. Falls back to memory when storage is unavailable
/// (e.g. widget tests), so the UI never fails because of it.
class UserPreferences extends ChangeNotifier {
  UserPreferences._();

  static final UserPreferences instance = UserPreferences._();

  static const maxRecentSearches = 6;
  static const maxSavedFilters = 6;

  final List<String> _recentSearches = [];
  final List<SavedFilter> _savedFilters = [];
  final Set<String> _blockedUids = {};
  final Set<String> _favoriteUids = {};

  /// Replaced in tests; null means Firebase is not running.
  @visibleForTesting
  CloudFirestoreService? blockServiceOverride;

  CloudFirestoreService? get _blockService =>
      blockServiceOverride ??
      (Firebase.apps.isNotEmpty ? CloudFirestoreService() : null);
  String? _loadedFor;
  Future<void>? _loading;

  List<String> get recentSearches => List.unmodifiable(_recentSearches);
  List<SavedFilter> get savedFilters => List.unmodifiable(_savedFilters);
  Set<String> get blockedUids => Set.unmodifiable(_blockedUids);

  bool isFavorite(String? uid) => uid != null && _favoriteUids.contains(uid);

  /// Saved students, most recently saved first.
  List<String> get favoriteUids => _favoriteUids.toList().reversed.toList();

  Future<void> toggleFavorite(String uid) async {
    if (!_favoriteUids.add(uid)) _favoriteUids.remove(uid);
    await _persist();
  }

  bool isBlocked(String? uid) => uid != null && _blockedUids.contains(uid);

  String get _owner => UserSession.userId ?? 'guest';
  String _key(String name) => 'skillswap.$_owner.$name';

  /// Loads the current account's preferences once; safe to call repeatedly.
  Future<void> ensureLoaded() {
    if (_loadedFor == _owner) return Future.value();
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    final owner = _owner;
    _recentSearches.clear();
    _savedFilters.clear();
    _blockedUids.clear();
    _favoriteUids.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      _recentSearches.addAll(prefs.getStringList(_key('recentSearches')) ?? []);
      _savedFilters.addAll(
        (prefs.getStringList(_key('savedFilters')) ?? [])
            .map(SavedFilter.decode)
            .whereType<SavedFilter>(),
      );
      _blockedUids.addAll(prefs.getStringList(_key('blockedUids')) ?? []);
      _favoriteUids.addAll(prefs.getStringList(_key('favoriteUids')) ?? []);
    } catch (error) {
      debugPrint('Local preferences unavailable, using memory only: $error');
    }
    _loadedFor = owner;
    notifyListeners();
    await _syncBlockedFromServer(owner);
  }

  Future<void> _syncBlockedFromServer(String owner) async {
    try {
      final remote = await _blockService?.getBlockedUserIds();
      if (remote == null || owner != _owner) return;
      _blockedUids
        ..clear()
        ..addAll(remote);
      await _persist();
    } catch (error) {
      debugPrint('Using the cached blocked list: $error');
    }
  }

  Future<void> _persist() async {
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key('recentSearches'), _recentSearches);
      await prefs.setStringList(
        _key('savedFilters'),
        _savedFilters.map((filter) => filter.encode()).toList(),
      );
      await prefs.setStringList(_key('blockedUids'), _blockedUids.toList());
      await prefs.setStringList(_key('favoriteUids'), _favoriteUids.toList());
    } catch (error) {
      debugPrint('Could not save local preferences: $error');
    }
  }

  Future<void> addRecentSearch(String query) async {
    final value = query.trim();
    if (value.length < 2) return;
    _recentSearches
      ..removeWhere((item) => item.toLowerCase() == value.toLowerCase())
      ..insert(0, value);
    if (_recentSearches.length > maxRecentSearches) {
      _recentSearches.removeRange(maxRecentSearches, _recentSearches.length);
    }
    await _persist();
  }

  Future<void> clearRecentSearches() async {
    _recentSearches.clear();
    await _persist();
  }

  Future<void> restoreRecentSearches(List<String> searches) async {
    _recentSearches
      ..clear()
      ..addAll(searches);
    await _persist();
  }

  /// Returns false when the same filter is already saved.
  Future<bool> saveFilter(SavedFilter filter) async {
    if (_savedFilters.contains(filter)) return false;
    _savedFilters.insert(0, filter);
    if (_savedFilters.length > maxSavedFilters) {
      _savedFilters.removeRange(maxSavedFilters, _savedFilters.length);
    }
    await _persist();
    return true;
  }

  Future<int> removeFilter(SavedFilter filter) async {
    final index = _savedFilters.indexOf(filter);
    if (index >= 0) _savedFilters.removeAt(index);
    await _persist();
    return index;
  }

  Future<void> insertFilter(int index, SavedFilter filter) async {
    if (_savedFilters.contains(filter)) return;
    _savedFilters.insert(index.clamp(0, _savedFilters.length), filter);
    await _persist();
  }

  /// Throws when the server could not save it, so a failed block is never
  /// shown as a success.
  Future<void> block(String uid) async {
    await ensureLoaded();
    await _blockService?.blockUser(uid);
    if (_blockedUids.add(uid)) await _persist();
  }

  Future<void> unblock(String uid) async {
    await ensureLoaded();
    await _blockService?.unblockUser(uid);
    if (_blockedUids.remove(uid)) await _persist();
  }

  /// Removes everything stored on this device for the current account.
  Future<void> eraseLocalData() async {
    _recentSearches.clear();
    _savedFilters.clear();
    _blockedUids.clear();
    _favoriteUids.clear();
    await _persist();
  }

  @visibleForTesting
  void resetForTest() {
    _favoriteUids.clear();
    blockServiceOverride = null;
    _recentSearches.clear();
    _savedFilters.clear();
    _blockedUids.clear();
    _loadedFor = null;
    _loading = null;
  }
}
