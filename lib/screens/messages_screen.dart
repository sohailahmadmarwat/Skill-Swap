import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/conversation.dart';
import '../models/message.dart';
import '../models/student.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../utils/dates.dart';
import '../utils/student_search.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/count_badge.dart';
import '../widgets/user_avatar.dart';

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key, this.firestoreService});

  final CloudFirestoreService? firestoreService;

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  late final CloudFirestoreService _service =
      widget.firestoreService ?? CloudFirestoreService();
  final _searchController = TextEditingController();
  StreamSubscription<List<Conversation>>? _subscription;
  List<Conversation>? _conversations;
  Object? _error;
  String _query = '';

  final Map<String, Student?> _profiles = {};
  final Set<String> _askedFor = {};

  /// Last messages of chats from before they were kept in the conversation.
  final Map<String, ConversationMessage?> _oldLast = {};

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _searchController.dispose();
    super.dispose();
  }

  void _subscribe() {
    unawaited(_subscription?.cancel());
    try {
      _subscription = _service.watchConversations().listen(
        (items) {
          if (!mounted) return;
          setState(() {
            _conversations = items;
            _error = null;
          });
          for (final item in items) {
            unawaited(_loadDetails(item));
          }
        },
        onError: (Object error) {
          if (mounted) setState(() => _error = error);
        },
      );
    } catch (error) {
      _error = error;
    }
  }

  void _retry() => setState(() {
    _error = null;
    _subscribe();
  });

  /// Names, and for an old chat its last message. Each is read once.
  Future<void> _loadDetails(Conversation item) async {
    final other = item.otherUid(_service.currentUserUid);
    if (other != null && _askedFor.add(other)) {
      Student? profile;
      try {
        profile = await _service.getPublicProfile(other);
      } catch (error) {
        debugPrint('Chat shown without a name: $error');
      }
      if (mounted) setState(() => _profiles[other] = profile);
    }
    if (item.lastMessage == null && _askedFor.add(item.id)) {
      try {
        final last = await _service.getLastMessage(item.id);
        if (mounted) setState(() => _oldLast[item.id] = last);
      } catch (error) {
        debugPrint('Chat shown without a preview: $error');
      }
    }
  }

  String get _errorText {
    final error = _error;
    if (error is FirebaseException) {
      return error.code == 'permission-denied' ||
              error.code == 'unauthenticated'
          ? 'Sign in to view your conversations.'
          : 'Could not load conversations (${error.code}). '
                'Check your connection.';
    }
    return 'Could not load conversations. Sign in and retry.';
  }

  ({String? senderUid, String text}) _last(Conversation item) {
    final last = item.lastMessage;
    if (last != null) return (senderUid: last.senderUid, text: last.text);
    final old = _oldLast[item.id];
    return old == null
        ? (senderUid: null, text: 'No messages yet')
        : (senderUid: old.senderUid, text: old.preview);
  }

  String _nameOf(String uid) =>
      _profiles[uid]?.name ??
      (_profiles.containsKey(uid) ? 'Student unavailable' : 'Loading...');

  bool _matches(Conversation item) =>
      _query.isEmpty ||
      normalizeSearch(
        _nameOf(item.otherUid(_service.currentUserUid) ?? ''),
      ).contains(_query) ||
      normalizeSearch(_last(item).text).contains(_query);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      title: const Text('Messages'),
    ),
    bottomNavigationBar: const AppBottomNav(current: 2),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            controller: _searchController,
            style: const TextStyle(color: AppColors.textPrimary),
            onChanged: (value) =>
                setState(() => _query = normalizeSearch(value)),
            decoration: InputDecoration(
              hintText: 'Search conversations',
              prefixIcon: const Icon(Icons.search, color: AppColors.primary),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
          ),
        ),
        Expanded(child: _body()),
      ],
    ),
  );

  Widget _body() {
    if (_error != null) {
      return _message(
        Icons.error_outline,
        _errorText,
        action: TextButton.icon(
          onPressed: _retry,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      );
    }
    final all = _conversations;
    if (all == null) return const Center(child: CircularProgressIndicator());
    if (all.isEmpty) {
      return _message(
        Icons.chat_bubble_outline,
        'No conversations yet. Accepted swap requests will appear here.',
        action: ElevatedButton.icon(
          onPressed: () => Navigator.pushNamed(context, '/swap-requests'),
          icon: const Icon(Icons.swap_horiz_rounded, size: 18),
          label: const Text('View My Requests'),
        ),
      );
    }
    final shown = all.where(_matches).toList();
    if (shown.isEmpty) {
      return _message(
        Icons.search_off_rounded,
        'No conversations match your search.',
      );
    }
    return ListView.separated(
      itemCount: shown.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 80),
      itemBuilder: (context, index) => _tile(shown[index]),
    );
  }

  Widget _tile(Conversation item) {
    final me = _service.currentUserUid;
    final other = item.otherUid(me);
    if (other == null) return const SizedBox.shrink();
    final last = _last(item);
    final unread = item.unreadFor(me);
    return ListTile(
      key: ValueKey('conversation-${item.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: UserAvatar(name: _nameOf(other), image: _profiles[other]?.image),
      title: Text(
        _nameOf(other),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        last.senderUid == me ? 'You: ${last.text}' : last.text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: unread > 0 ? AppColors.textPrimary : AppColors.textSecondary,
          fontSize: 13.5,
          fontWeight: unread > 0 ? FontWeight.w500 : FontWeight.normal,
        ),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            listTime(item.updatedAt),
            style: TextStyle(
              color: unread > 0 ? AppColors.accent : AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
          if (unread > 0) ...[
            const SizedBox(height: 4),
            CountPill(unread, key: ValueKey('unread-${item.id}')),
          ],
        ],
      ),
      onTap: () => Navigator.pushNamed<void>(
        context,
        '/chat',
        arguments: item.requestId,
      ),
    );
  }

  Widget _message(IconData icon, String text, {Widget? action}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: AppColors.textSecondary, size: 40),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          if (action != null) ...[const SizedBox(height: 14), action],
        ],
      ),
    ),
  );
}
