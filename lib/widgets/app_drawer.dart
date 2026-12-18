import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/user_session.dart';
import '../services/app_activity.dart';
import '../services/cloud_firestore_services.dart';
import '../services/firebase_auth_service.dart';
import '../theme/colors.dart';
import 'count_badge.dart';
import 'help_center.dart';
import 'how_it_works.dart';
import 'user_avatar.dart';

// Screen 13 in Mockup: Navigation Drawer / Sidebar
class AppDrawer extends StatefulWidget {
  final String currentRoute;
  final CloudFirestoreService? firestoreService;

  const AppDrawer({
    super.key,
    this.currentRoute = '/home',
    this.firestoreService,
  });

  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  bool _isAdmin = false;

  @override
  void initState() {
    super.initState();
    _checkAdminStatus();
  }

  Future<void> _checkAdminStatus() async {
    try {
      final service =
          widget.firestoreService ??
          (Firebase.apps.isNotEmpty ? CloudFirestoreService() : null);
      if (service == null) return;
      final isAdmin = await service.isCurrentUserAdmin();
      if (mounted && isAdmin) {
        setState(() => _isAdmin = true);
      }
    } catch (_) {
      // Safe fallback when drawer renders in isolated widget tests.
    }
  }

  String get currentRoute => widget.currentRoute;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppActivity.instance,
    builder: (context, _) => _buildDrawer(context),
  );

  static String? _count(int value) =>
      value == 0 ? null : '${CountBadge.label(value)} new';

  Widget _buildDrawer(BuildContext context) {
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
                padding: const EdgeInsets.fromLTRB(20, 36, 20, 14),
                decoration: const BoxDecoration(color: AppColors.surface),
                child: Row(
                  children: [
                    // User Avatar with dynamic first letter fallback for logged-in user
                    UserAvatar(
                      name: UserSession.currentUser.name,
                      image: UserSession.currentUser.image,
                      radius: 28,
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
                              color: AppColors.accent.withValues(alpha: 0.9),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right,
                      color: AppColors.textSecondary,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(color: AppColors.border, height: 1),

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
                  icon: Icons.auto_awesome_outlined,
                  title: 'Find Matches',
                  isSelected: currentRoute == '/match',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/match');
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
                  badge: _count(AppActivity.instance.pendingRequests),
                  isSelected: currentRoute == '/swap-requests',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/swap-requests');
                  },
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.chat_bubble_outline,
                  title: 'Messages',
                  badge: _count(AppActivity.instance.unreadMessages),
                  isSelected: currentRoute == '/messages',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/messages');
                  },
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.event_available_outlined,
                  title: 'Sessions',
                  badge: _count(AppActivity.instance.pendingSessions),
                  isSelected: currentRoute == '/schedule',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/schedule');
                  },
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.edit_outlined,
                  title: 'Edit Profile & Skills',
                  isSelected: currentRoute == '/edit-profile',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/edit-profile');
                  },
                ),
                if (_isAdmin)
                  _buildDrawerItem(
                    context: context,
                    icon: Icons.admin_panel_settings_outlined,
                    title: 'Admin Security Center',
                    isSelected: currentRoute == '/admin',
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/admin');
                    },
                  ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.manage_accounts_outlined,
                  title: 'Account & Privacy',
                  isSelected: currentRoute == '/account',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/account');
                  },
                ),
                _buildDrawerItem(
                  key: const ValueKey('howItWorksItem'),
                  context: context,
                  icon: Icons.lightbulb_outline_rounded,
                  title: 'How SkillSwap Works',
                  onTap: () {
                    Navigator.pop(context);
                    showHowItWorks(context);
                  },
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.help_outline,
                  title: 'Help & Support',
                  onTap: () {
                    Navigator.pop(context);
                    _showHelpDialog(context);
                  },
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Divider(color: AppColors.border),
                ),
                _buildDrawerItem(
                  context: context,
                  icon: Icons.logout,
                  title: 'Log Out',
                  isDestructive: true,
                  onTap: () {
                    _signOut(context);
                  },
                ),
              ],
            ),
          ),

          // Footer with mountain landscape aesthetic and slogan
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(color: AppColors.surface),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.terrain,
                      color: AppColors.primary,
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
                    color: AppColors.accent,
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

  void _showHelpDialog(BuildContext context) {
    showHelpCenter(context);
  }

  Future<void> _signOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out of SkillSwap?'),
        content: const Text(
          'You will need to sign in again to view your messages, requests, and scheduled sessions.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.textPrimary,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    Navigator.pop(context);
    try {
      await FirebaseAuthService().signOut();
      UserSession.clear();
      if (!context.mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
    } on FirebaseAuthException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message ?? 'Could not sign out (${error.code}).'),
        ),
      );
    } on FirebaseException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message ?? 'Could not sign out (${error.code}).'),
        ),
      );
    }
  }

  // Helper widget function for each Drawer ListTile
  Widget _buildDrawerItem({
    Key? key,
    required BuildContext context,
    required IconData icon,
    required String title,
    String? badge,
    bool isSelected = false,
    bool isDestructive = false,
    required VoidCallback onTap,
  }) {
    final activeColor = isDestructive
        ? AppColors.error
        : (isSelected ? AppColors.accent : AppColors.textSecondary);

    return Container(
      key: key,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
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
        // Standard density keeps every drawer row at least 48dp tall.
        minTileHeight: 48,
        selected: isSelected,
        leading: Icon(icon, color: activeColor, size: 21),
        title: Text(
          title,
          style: TextStyle(
            color: isDestructive ? AppColors.error : AppColors.textPrimary,
            fontSize: 15,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        trailing: badge != null
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  badge,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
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
