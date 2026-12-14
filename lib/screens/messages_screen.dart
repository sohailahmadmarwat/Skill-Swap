import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/conversation.dart';
import '../models/message.dart';
import '../models/student.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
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
  final TextEditingController _searchController = TextEditingController();
  final Map<String, Future<Student?>> _profileFutures = {};
  final Map<String, Student?> _profiles = {};
  final Map<String, Stream<List<ConversationMessage>>> _messageStreams = {};
  final Map<String, ConversationMessage?> _latestMessages = {};
  String? _currentUid;
  String? _streamCreationError;
  Stream<List<Conversation>>? _conversations;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _subscribe() {
    try {
      final uid = _service.currentUserUid;
      if (uid == null || uid.isEmpty) {
        throw StateError('An authenticated user is required.');
      }
      _currentUid = uid;
      _conversations = _service.watchConversations();
      _streamCreationError = null;
    } catch (error) {
      _currentUid = null;
      _conversations = null;
      _streamCreationError = _loadError(error);
    }
  }

  void _retry() {
    setState(() {
      _messageStreams.clear();
      _latestMessages.clear();
      _subscribe();
    });
  }

  String _loadError(Object error) {
    if (error is FirebaseException) {
      return error.code == 'permission-denied' ||
              error.code == 'unauthenticated'
          ? 'Sign in to view your conversations.'
          : 'Could not load conversations (${error.code}). Check your connection.';
    }
    return 'Could not load conversations. Sign in and retry.';
  }

  Future<Student?> _profileFor(String uid) =>
      _profileFutures.putIfAbsent(uid, () => _loadProfile(uid));

  Future<Student?> _loadProfile(String uid) async {
    final profile = await _service.getPublicProfile(uid);
    if (mounted) setState(() => _profiles[uid] = profile);
    return profile;
  }

  Stream<List<ConversationMessage>> _messageStreamFor(String conversationId) =>
      _messageStreams.putIfAbsent(conversationId, () {
        try {
          return _service.watchMessages(conversationId);
        } catch (error, stackTrace) {
          return Stream<List<ConversationMessage>>.error(error, stackTrace);
        }
      });

  String? _otherUid(Conversation conversation) {
    final uid = _currentUid;
    if (uid == null || !conversation.participantUids.contains(uid)) {
      return null;
    }
    return conversation.participantUids.firstWhere(
      (participant) => participant != uid,
    );
  }

  void _rememberLatestMessage(
    String conversationId,
    ConversationMessage? message,
  ) {
    final hadPreviousValue = _latestMessages.containsKey(conversationId);
    final previous = _latestMessages[conversationId];
    if (hadPreviousValue &&
        previous?.id == message?.id &&
        previous?.preview == message?.preview) {
      return;
    }

    _latestMessages[conversationId] = message;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  bool _matchesSearch(Conversation conversation) {
    if (_query.isEmpty) return true;
    final otherUid = _otherUid(conversation);
    if (otherUid == null) return false;
    final name = _profiles[otherUid]?.name.toLowerCase() ?? '';
    final message =
        _latestMessages[conversation.id]?.preview.toLowerCase() ?? '';
    return name.contains(_query) || message.contains(_query);
  }

  String _timeLabel(DateTime value) {
    final local = value.toLocal();
    final now = DateTime.now();
    if (local.year == now.year &&
        local.month == now.month &&
        local.day == now.day) {
      final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
      final minute = local.minute.toString().padLeft(2, '0');
      return '$hour:$minute ${local.hour >= 12 ? 'PM' : 'AM'}';
    }
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    return '$day/$month/${local.year}';
  }

  Widget _stateMessage({
    required IconData icon,
    required String message,
    VoidCallback? onRetry,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.textMuted, size: 40),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: onAction,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: Text(actionLabel),
              ),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final conversationStream = _conversations;
    if (conversationStream == null) {
      return _buildScaffold(
        body: _stateMessage(
          icon: Icons.error_outline,
          message: _streamCreationError ?? 'Could not load conversations.',
          onRetry: _retry,
        ),
      );
    }

    return StreamBuilder<List<Conversation>>(
      stream: conversationStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _buildScaffold(
            body: _stateMessage(
              icon: Icons.error_outline,
              message: _loadError(snapshot.error!),
              onRetry: _retry,
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return _buildScaffold(
            body: const Center(
              child: CircularProgressIndicator(color: AppColors.accentCyan),
            ),
          );
        }

        final conversations = snapshot.data ?? const <Conversation>[];
        if (conversations.isEmpty) {
          return _buildScaffold(
            body: _stateMessage(
              icon: Icons.chat_bubble_outline,
              message:
                  'No conversations yet. Accepted swap requests will appear here.',
              actionLabel: 'View My Requests',
              onAction: () => Navigator.pushNamed(context, '/swap-requests'),
            ),
          );
        }

        final hasSearchResult = conversations.any(_matchesSearch);
        return _buildScaffold(
          body: Stack(
            children: [
              ListView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                itemCount: conversations.length,
                itemBuilder: (context, index) {
                  final conversation = conversations[index];
                  return _buildConversationTile(conversation);
                },
              ),
              if (_query.isNotEmpty && !hasSearchResult)
                _stateMessage(
                  icon: Icons.search_off_rounded,
                  message: 'No conversations match your search.',
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildConversationTile(Conversation conversation) {
    final otherUid = _otherUid(conversation);
    if (otherUid == null) {
      return const SizedBox.shrink();
    }
    final profileFuture = _profileFor(otherUid);
    final messageStream = _messageStreamFor(conversation.id);

    return Visibility(
      key: ValueKey('conversation-${conversation.id}'),
      visible: _matchesSearch(conversation),
      maintainState: true,
      child: StreamBuilder<List<ConversationMessage>>(
        stream: messageStream,
        builder: (context, messageSnapshot) {
          final messages = messageSnapshot.data;
          final latest = messages == null || messages.isEmpty
              ? null
              : messages.last;
          if (messageSnapshot.hasData) {
            _rememberLatestMessage(conversation.id, latest);
          }
          final preview = messageSnapshot.hasError
              ? 'Message preview unavailable'
              : messageSnapshot.connectionState == ConnectionState.waiting &&
                    !messageSnapshot.hasData
              ? 'Loading latest message...'
              : latest?.preview ?? 'No messages yet';

          return FutureBuilder<Student?>(
            future: profileFuture,
            builder: (context, profileSnapshot) {
              final profile = profileSnapshot.data;
              final name =
                  profile?.name ??
                  (profileSnapshot.hasError
                      ? 'Student unavailable'
                      : 'Loading student...');
              final previewTime = latest?.createdAt ?? conversation.updatedAt;

              return Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 4,
                    ),
                    leading: UserAvatar(
                      name: name,
                      image: profile?.image,
                      radius: 24,
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        preview,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    trailing: Text(
                      _timeLabel(previewTime),
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                    onTap: () => Navigator.pushNamed<void>(
                      context,
                      '/chat',
                      arguments: conversation.requestId,
                    ),
                  ),
                  const Divider(color: Color(0xFF1C1A3F), height: 1),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildScaffold({required Widget body}) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 20,
        title: const Text(
          'Messages',
          style: TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0x80161536),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: TextField(
                controller: _searchController,
                style: const TextStyle(color: Colors.white),
                onChanged: (value) {
                  setState(() => _query = value.trim().toLowerCase());
                },
                decoration: InputDecoration(
                  hintText: 'Search conversations...',
                  hintStyle: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                  ),
                  prefixIcon: const Icon(
                    Icons.search,
                    color: AppColors.accentCyan,
                    size: 20,
                  ),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(
                            Icons.close,
                            color: AppColors.textMuted,
                            size: 18,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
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
          ),
          const SizedBox(height: 6),
          Expanded(child: body),
        ],
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _buildBottomNav() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF100F29),
        border: Border(top: BorderSide(color: AppColors.cardBorder, width: 1)),
      ),
      child: BottomNavigationBar(
        currentIndex: 2,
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
            Navigator.pushReplacementNamed(context, '/home');
          } else if (index == 1) {
            Navigator.pushNamed(context, '/search');
          } else if (index == 3) {
            Navigator.pushNamed(context, '/my-profile');
          }
        },
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.search_rounded),
            label: 'Search',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.chat_bubble_rounded),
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
