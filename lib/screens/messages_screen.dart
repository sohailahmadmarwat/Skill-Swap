import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/conversation.dart';
import '../models/message.dart';
import '../models/student.dart';
import '../services/app_activity.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../utils/dates.dart';
import '../utils/friendly_errors.dart';
import '../utils/student_search.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/app_search_field.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/count_badge.dart';
import '../widgets/message_ticks.dart';
import '../widgets/user_avatar.dart';

/// The list of chats. Tap to open one, hold to delete it.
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

  /// Opens when a chat is held down.
  Future<void> _showChatOptions(Conversation item, String name) async {
    unawaited(HapticFeedback.mediumImpact());
    final delete = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheet) => SafeArea(
        // "Delete chat" row in the bottom sheet
        child: ListTile(
          key: const ValueKey('deleteChatOption'),
          leading: Icon(Icons.delete_outline_rounded, color: AppColors.error),
          title: Text('Delete chat', style: TextStyle(color: AppColors.error)),
          subtitle: Text(name),
          onTap: () => Navigator.pop(sheet, true),
        ),
      ),
    );
    if (delete != true || !mounted) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this chat?',
      message:
          'The messages are removed for you, on all your devices. $name keeps '
          'their copy. You stay connected and can write again at any time.',
      confirmLabel: 'Delete chat',
      cancelLabel: 'Cancel',
      icon: Icons.delete_outline_rounded,
    );
    if (confirmed && mounted) await _deleteChat(item);
  }

  Future<void> _deleteChat(Conversation item) async {
    final activity = AppActivity.instance;
    final messenger = ScaffoldMessenger.of(context);
    final before = activity.chatClearedAt(item.requestId);
    activity.clearChat(item.requestId, item.updatedAt);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    say('Chat deleted.');
    try {
      await _service.deleteChatForMe(item.requestId);
    } catch (error) {
      activity.restoreChat(item.requestId, before);
      say(friendlyError(error, action: 'delete the chat'));
      return;
    }
    if (item.unreadFor(_service.currentUserUid) == 0) return;
    try {
      // Otherwise the old count would come back with the next message.
      await _service.markConversationRead(item.requestId);
    } catch (error) {
      debugPrint('Unread count kept: $error');
    }
  }

  /// Draws the page: title, search box and the list.
  @override
  Widget build(BuildContext context) => Scaffold(
    // Top bar
    appBar: AppBar(
      automaticallyImplyLeading: false,
      title: const Text('Messages'),
    ),
    // Bar at the bottom with the four main pages
    bottomNavigationBar: const AppBottomNav(current: 2),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          // Search box for names and messages
          child: AppSearchField(
            controller: _searchController,
            hintText: 'Search conversations',
            onChanged: (value) =>
                setState(() => _query = normalizeSearch(value)),
            suffixIcon: _query.isEmpty
                ? null
                // "x" button; clears the search
                : IconButton(
                    tooltip: 'Clear search',
                    icon: Icon(Icons.close, color: AppColors.textSecondary),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                  ),
          ),
        ),
        // The chat list. Rebuilt when a chat is deleted or comes back.
        Expanded(
          child: ListenableBuilder(
            listenable: AppActivity.instance,
            builder: (context, _) => _body(),
          ),
        ),
      ],
    ),
  );

  /// The list, or a text when loading failed or there is nothing to show.
  Widget _body() {
    if (_error != null) {
      return _message(
        Icons.error_outline,
        _errorText,
        // "Retry" button after a failed load
        action: TextButton.icon(
          onPressed: _retry,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      );
    }
    final loaded = _conversations;
    if (loaded == null) return const Center(child: CircularProgressIndicator());
    final all = [
      for (final item in loaded)
        if (!AppActivity.instance.isChatDeleted(item)) item,
    ];
    if (all.isEmpty && loaded.isNotEmpty) {
      return _message(
        Icons.chat_bubble_outline,
        'No chats here. A deleted chat comes back when someone writes again, '
        'or when you tap Message on their profile and write to them.',
      );
    }
    if (all.isEmpty) {
      return _message(
        Icons.chat_bubble_outline,
        'No conversations yet. Accepted swap requests will appear here.',
        // "View My Requests" button when there are no chats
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
    // The list with a thin line between the chats
    return ListView.separated(
      itemCount: shown.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 80),
      itemBuilder: (context, index) => _tile(shown[index]),
    );
  }

  /// One chat: photo, name, last message, time and unread number.
  Widget _tile(Conversation item) {
    final me = _service.currentUserUid;
    final other = item.otherUid(me);
    if (other == null) return const SizedBox.shrink();
    final last = _last(item);
    final unread = item.unreadFor(me);
    // The row
    return ListTile(
      key: ValueKey('conversation-${item.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      // Photo
      leading: UserAvatar(name: _nameOf(other), image: _profiles[other]?.image),
      // Name
      title: Text(
        _nameOf(other),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Row(
        children: [
          // Ticks: one when sent, two when the other student is online or was
          // since, two coloured ones when read. Call entries have none.
          if (item.lastMessage != null &&
              last.senderUid == me &&
              !item.lastMessage!.id.startsWith('call_')) ...[
            LastMessageTicks(
              key: ValueKey('ticks-${item.id}'),
              conversation: item,
              otherUid: other,
              service: _service,
            ),
            const SizedBox(width: 4),
          ],
          // Preview of the last message
          Expanded(
            // Bold while unread
            child: Text(
              last.senderUid == me ? 'You: ${last.text}' : last.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: unread > 0
                    ? AppColors.textPrimary
                    : AppColors.textSecondary,
                fontSize: 13.5,
                fontWeight: unread > 0 ? FontWeight.w500 : FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
      // Right side: time and unread number
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Time or date of the last message
          Text(
            listTime(item.updatedAt),
            style: TextStyle(
              color: unread > 0 ? AppColors.accent : AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
          if (unread > 0) ...[
            const SizedBox(height: 4),
            // Number of unread messages
            CountPill(unread, key: ValueKey('unread-${item.id}')),
          ],
        ],
      ),
      // Hold a chat to delete it.
      onLongPress: () => unawaited(_showChatOptions(item, _nameOf(other))),
      onTap: () => Navigator.pushNamed<void>(
        context,
        '/chat',
        arguments: item.requestId,
      ),
    );
  }

  /// An icon with a text and an optional button, for an empty list.
  Widget _message(IconData icon, String text, {Widget? action}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: AppColors.textSecondary, size: 40),
          const SizedBox(height: 12),
          // Text
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
          if (action != null) ...[const SizedBox(height: 14), action],
        ],
      ),
    ),
  );
}
