import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/student.dart';
import '../services/cloud_firestore_services.dart';
import '../services/user_preferences.dart';
import '../theme/colors.dart';
import '../widgets/page_frame.dart';
import '../widgets/student_card.dart';

/// The students saved with the heart on their card.
class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key, this.firestoreService});

  final CloudFirestoreService? firestoreService;

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  final _prefs = UserPreferences.instance;
  final Map<String, Future<Student?>> _profiles = {};
  CloudFirestoreService? _service;

  CloudFirestoreService? get _firestore =>
      widget.firestoreService ??
      (Firebase.apps.isEmpty ? null : (_service ??= CloudFirestoreService()));

  @override
  void initState() {
    super.initState();
    unawaited(_prefs.ensureLoaded());
  }

  Future<Student?> _profile(String uid) => _profiles.putIfAbsent(
    uid,
    () =>
        _firestore?.getPublicProfile(uid).catchError((Object _) => null) ??
        Future<Student?>.value(null),
  );

  @override
  // The whole page
  Widget build(BuildContext context) => Scaffold(
    // Top bar
    appBar: AppBar(title: const Text('Favorites')),
    // Rebuilds when a heart is tapped anywhere in the app
    body: ListenableBuilder(
      listenable: _prefs,
      builder: (context, _) {
        final uids = _prefs.favoriteUids
            .where((uid) => !_prefs.isBlocked(uid))
            .toList();
        // Nothing saved yet
        if (uids.isEmpty) return _empty();
        // The list of saved students
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(
            PageFrame.margin,
            12,
            PageFrame.margin,
            24,
          ),
          itemCount: uids.length,
          itemBuilder: (context, index) {
            final uid = uids[index];
            // Loads one student's profile
            return FutureBuilder<Student?>(
              key: ValueKey('favorite-$uid'),
              future: _profile(uid),
              builder: (context, snapshot) {
                final student = snapshot.data;
                if (snapshot.connectionState != ConnectionState.done) {
                  // Loading circle for this row
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (student == null) return _missing(uid);
                // The student card with a filled heart
                return StudentCard(
                  student: student,
                  isFavorite: true,
                  onFavoriteToggle: () => unawaited(_prefs.toggleFavorite(uid)),
                );
              },
            );
          },
        );
      },
    ),
  );

  /// Row for a saved student whose account no longer exists.
  Widget _missing(String uid) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DecoratedBox(
      decoration: AppColors.card(),
      // Icon, message and Remove button
      child: ListTile(
        leading: Icon(
          Icons.person_off_outlined,
          color: AppColors.textSecondary,
        ),
        title: Text(
          'This profile is no longer available.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        // "Remove" button
        trailing: TextButton(
          onPressed: () => unawaited(_prefs.toggleFavorite(uid)),
          child: const Text('Remove'),
        ),
      ),
    ),
  );

  /// Shown when nothing is saved: icon, text and a button.
  Widget _empty() => Center(
    child: Padding(
      padding: const EdgeInsets.all(PageFrame.margin),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.favorite_border, color: AppColors.accent, size: 48),
          const SizedBox(height: 12),
          // Heading
          Text(
            'No favorites yet',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          // Hint
          Text(
            'Tap the heart on a student card to save them here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          // "Find students" button, back to Home
          ElevatedButton.icon(
            onPressed: () => Navigator.pushNamedAndRemoveUntil(
              context,
              '/home',
              (route) => false,
            ),
            icon: const Icon(Icons.search_rounded),
            label: const Text('Find students'),
          ),
        ],
      ),
    ),
  );
}
