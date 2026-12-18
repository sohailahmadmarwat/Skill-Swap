import 'package:flutter/material.dart';

import '../services/app_activity.dart';
import '../theme/colors.dart';
import 'count_badge.dart';

/// Home, Search, Messages and Profile, with the unread count on Messages.
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({super.key, required this.current});

  final int current;

  static const _routes = ['/home', '/search', '/messages', '/my-profile'];

  void _open(BuildContext context, int index) {
    if (index == current) return;
    final navigator = Navigator.of(context);
    if (index == 0) {
      // Home is normally underneath, with its list and scroll position intact.
      var found = false;
      navigator.popUntil((route) {
        found = route.settings.name == '/home';
        return found || route.isFirst;
      });
      if (!found) navigator.pushReplacementNamed('/home');
    } else if (current == 0) {
      navigator.pushNamed(_routes[index]);
    } else {
      navigator.pushReplacementNamed(_routes[index]);
    }
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: AppColors.border)),
    ),
    child: ListenableBuilder(
      listenable: AppActivity.instance,
      builder: (context, _) => BottomNavigationBar(
        currentIndex: current,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        backgroundColor: AppColors.surface,
        selectedItemColor: AppColors.accent,
        unselectedItemColor: AppColors.textSecondary,
        selectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
        unselectedLabelStyle: const TextStyle(fontSize: 12),
        onTap: (index) => _open(context, index),
        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home_filled),
            label: 'Home',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.search_rounded),
            label: 'Search',
          ),
          BottomNavigationBarItem(
            icon: CountBadge(
              AppActivity.instance.unreadMessages,
              child: Icon(
                current == 2
                    ? Icons.chat_bubble_rounded
                    : Icons.chat_bubble_outline,
              ),
            ),
            label: 'Messages',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            label: 'Profile',
          ),
        ],
      ),
    ),
  );
}
