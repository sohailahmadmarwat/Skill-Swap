import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../models/scheduled_session.dart';
import '../models/security_report.dart';
import '../models/session_rating.dart';
import '../models/student.dart';
import '../models/swap_request.dart';
import '../services/cloud_firestore_services.dart';
import '../theme/colors.dart';
import '../widgets/user_avatar.dart';
import '../widgets/page_frame.dart';

/// Admin Security Center: reports, users, audit log and ratings. Only accounts
/// listed in Firestore `admins` can open it.
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key, this.firestoreService});

  final CloudFirestoreService? firestoreService;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final CloudFirestoreService _service =
      widget.firestoreService ?? CloudFirestoreService();
  late final TabController _tabController;
  final TextEditingController _userSearchController = TextEditingController();

  late Future<bool> _adminCheckFuture;
  bool _streamsStarted = false;
  bool _showOpenReportsOnly = true;
  String _userQuery = '';
  bool _actionInFlight = false;

  List<Student> _profiles = const [];
  List<SecurityReport> _reports = const [];
  List<UserSuspension> _suspensions = const [];
  List<AdminAuditLog> _auditLogs = const [];
  List<SessionRating> _ratings = const [];
  List<SwapRequest> _swapRequests = const [];
  List<ScheduledSession> _sessions = const [];

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _adminCheckFuture = _verifyAdmin();
  }

  @override
  void dispose() {
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    _tabController.dispose();
    _userSearchController.dispose();
    super.dispose();
  }

  Future<bool> _verifyAdmin() async {
    final isAdmin = await _service.isCurrentUserAdmin();
    if (isAdmin && mounted && !_streamsStarted) {
      _startStreams();
    }
    return isAdmin;
  }

  void _startStreams() {
    _streamsStarted = true;
    _subscriptions.addAll([
      _service.watchPublicProfiles().listen((data) {
        if (mounted) setState(() => _profiles = data);
      }, onError: (_) {}),
      _service.watchAllReports().listen((data) {
        if (mounted) setState(() => _reports = data);
      }, onError: (_) {}),
      _service.watchAllSuspensions().listen((data) {
        if (mounted) setState(() => _suspensions = data);
      }, onError: (_) {}),
      _service.watchAuditLogs().listen((data) {
        if (mounted) setState(() => _auditLogs = data);
      }, onError: (_) {}),
      _service.watchAllSessionRatings().listen((data) {
        if (mounted) setState(() => _ratings = data);
      }, onError: (_) {}),
      _service.watchAllSwapRequestsForAdmin().listen((data) {
        if (mounted) setState(() => _swapRequests = data);
      }, onError: (_) {}),
      _service.watchAllScheduledSessionsForAdmin().listen((data) {
        if (mounted) setState(() => _sessions = data);
      }, onError: (_) {}),
    ]);
  }

  Student? _profileByUid(String uid) {
    for (final student in _profiles) {
      if (student.id == uid) return student;
    }
    return null;
  }

  UserSuspension? _suspensionByUid(String uid) {
    for (final item in _suspensions) {
      if (item.uid == uid) return item;
    }
    return null;
  }

  String _displayName(String uid) => _profileByUid(uid)?.name ?? uid;

  String _formatDate(DateTime value) {
    final local = value.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$day/$month/${local.year} $hour:$min';
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.surface,
        content: Text(
          message,
          style: TextStyle(color: isError ? AppColors.error : AppColors.accent),
        ),
      ),
    );
  }

  Future<String?> _promptReason({
    required String title,
    required String subtitle,
    required String confirmLabel,
    String hintText = 'Enter reason for audit log...',
    bool destructive = false,
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      // Pop-up that asks the admin for a reason before an action
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: AppColors.border),
        ),
        // Pop-up title
        title: Text(
          title,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        // Pop-up content: explanation and the reason box
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Explanation of the action
            Text(
              subtitle,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            // Text box for the reason
            TextField(
              controller: controller,
              maxLines: 3,
              maxLength: 500,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: hintText,
                hintStyle: TextStyle(color: AppColors.textSecondary),
                filled: true,
                fillColor: AppColors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
        actions: [
          // Cancel button
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          // Confirm button: red for a destructive action, teal otherwise
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: destructive
                  ? AppColors.danger
                  : AppColors.primary,
              foregroundColor: AppColors.onPrimary,
            ),
            onPressed: () {
              final text = controller.text.trim();
              if (text.isEmpty) return;
              Navigator.pop(context, text);
            },
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _runAdminAction(
    Future<void> Function() action, {
    required String successMessage,
  }) async {
    if (_actionInFlight) return;
    setState(() => _actionInFlight = true);
    try {
      await action();
      _showSnack(successMessage);
    } on FirebaseException catch (error) {
      _showSnack(
        error.message ?? 'Action denied (${error.code}).',
        isError: true,
      );
    } catch (error) {
      _showSnack(error.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _actionInFlight = false);
    }
  }

  Future<void> _suspendStudent(String targetUid) async {
    final reason = await _promptReason(
      title: 'Suspend Account',
      subtitle:
          'Suspend ${_displayName(targetUid)}? They will be immediately blocked by Firestore security rules from messaging, requests, scheduling, and profile writes.',
      confirmLabel: 'Suspend Account',
      destructive: true,
    );
    if (reason == null) return;
    await _runAdminAction(
      () => _service.suspendUser(targetUid: targetUid, reason: reason),
      successMessage: 'Account suspended and logged to audit trail.',
    );
  }

  Future<void> _unsuspendStudent(String targetUid) async {
    final note = await _promptReason(
      title: 'Reinstate Account',
      subtitle: 'Restore full verified access for ${_displayName(targetUid)}?',
      confirmLabel: 'Reinstate Account',
      hintText: 'Note for audit log (e.g. issue resolved)...',
    );
    if (note == null) return;
    await _runAdminAction(
      () => _service.unsuspendUser(targetUid: targetUid, note: note),
      successMessage: 'Account reinstated and logged to audit trail.',
    );
  }

  Future<void> _resolveReport(
    SecurityReport report,
    SecurityReportStatus status,
  ) async {
    final note = await _promptReason(
      title: status == SecurityReportStatus.resolved
          ? 'Resolve Report'
          : 'Dismiss Report',
      subtitle:
          'Record resolution notes for this ${report.category.label} report.',
      confirmLabel: status == SecurityReportStatus.resolved
          ? 'Mark Resolved'
          : 'Dismiss',
      hintText: 'Resolution note...',
    );
    if (note == null) return;
    await _runAdminAction(
      () => _service.updateReportStatus(
        reportId: report.id,
        status: status,
        resolutionNote: note,
      ),
      successMessage: 'Report marked as ${status.name}.',
    );
  }

  Future<void> _removeProfile(Student student) async {
    final uid = student.id;
    if (uid == null) return;
    final reason = await _promptReason(
      title: 'Remove Public Profile',
      subtitle:
          'Remove ${student.name} from public student discovery? This action is recorded in the audit log.',
      confirmLabel: 'Remove Profile',
      destructive: true,
    );
    if (reason == null) return;
    await _runAdminAction(
      () => _service.removePublicProfileAsAdmin(targetUid: uid, reason: reason),
      successMessage: 'Public profile removed and logged.',
    );
  }

  Future<void> _removeRating(SessionRating rating) async {
    final reason = await _promptReason(
      title: 'Remove Abusive Rating',
      subtitle: 'Delete this ${rating.rating}-star rating permanently?',
      confirmLabel: 'Delete Rating',
      destructive: true,
    );
    if (reason == null) return;
    await _runAdminAction(
      () => _service.removeSessionRatingAsAdmin(
        ratingId: rating.id,
        reason: reason,
      ),
      successMessage: 'Rating removed and logged.',
    );
  }

  @override
  Widget build(BuildContext context) {
    // Waits for the admin check before showing anything
    return FutureBuilder<bool>(
      future: _adminCheckFuture,
      builder: (context, snapshot) {
        // While checking: a loading circle
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            appBar: AppBar(title: const Text('Admin Security Center')),
            body: Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            ),
          );
        }

        // Not an admin: the "access restricted" page
        if (snapshot.data != true) {
          return _buildAccessDenied();
        }

        final openCount = _reports
            .where((r) => r.status == SecurityReportStatus.open)
            .length;

        // The dashboard itself
        return Scaffold(
          // Top bar with back arrow, title and tabs
          appBar: AppBar(
            // Back arrow
            leading: IconButton(
              tooltip: 'Back',
              icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
            // Shield icon and title
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.admin_panel_settings_outlined,
                  color: AppColors.primary,
                  size: 22,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Admin Security Center',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                ),
              ],
            ),
            // The four tabs
            bottom: TabBar(
              controller: _tabController,
              isScrollable: true,
              indicatorColor: AppColors.accent,
              labelColor: AppColors.accent,
              unselectedLabelColor: AppColors.textSecondary,
              tabs: [
                // Tab 1: totals
                const Tab(text: 'Overview'),
                // Tab 2: reports, with the number still open
                Tab(text: openCount > 0 ? 'Reports ($openCount)' : 'Reports'),
                // Tab 3: all students
                Tab(text: 'Users (${_profiles.length})'),
                // Tab 4: admin actions and ratings
                const Tab(text: 'Audit & Reviews'),
              ],
            ),
          ),
          // The page of each tab, in the same order as the tabs above
          body: TabBarView(
            controller: _tabController,
            children: [
              _buildOverviewTab(openCount),
              _buildReportsTab(),
              _buildUsersTab(),
              _buildAuditAndRatingsTab(),
            ],
          ),
        );
      },
    );
  }

  /// Shown to anyone who is not an admin.
  Widget _buildAccessDenied() {
    return Scaffold(
      appBar: AppBar(title: const Text('Admin Security Center')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(PageFrame.margin),
          // Card in the middle of the page
          child: Container(
            constraints: const BoxConstraints(maxWidth: PageFrame.maxWidth),
            padding: const EdgeInsets.all(24),
            decoration: AppColors.card(radius: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.shield_outlined, color: AppColors.error, size: 52),
                const SizedBox(height: 14),
                // Heading
                Text(
                  'Admin Access Restricted',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                // Explanation
                Text(
                  'This dashboard is enforced by server-side Firebase Security Rules and is only accessible to authorized platform administrators.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
                // Button back to the app
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: const Text('Return to App'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Tab 1: number cards and the list of security rules.
  Widget _buildOverviewTab(int openReports) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Number cards; they wrap to the next line on a narrow screen
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            // Card: number of profiles. Tapping it opens the Users tab
            _metricCard(
              label: 'Verified Profiles',
              value: '${_profiles.length}',
              icon: Icons.people_outline,
              color: AppColors.accent,
              onTap: () => _tabController.animateTo(2),
            ),
            // Card: open reports. Tapping it opens the Reports tab
            _metricCard(
              label: 'Open Reports',
              value: '$openReports',
              icon: Icons.flag_outlined,
              color: openReports > 0 ? AppColors.error : AppColors.accent,
              onTap: () => _tabController.animateTo(1),
            ),
            // Card: suspended accounts. Turns red when there are any
            _metricCard(
              label: 'Suspended Accounts',
              value: '${_suspensions.length}',
              icon: Icons.block_rounded,
              color: _suspensions.isNotEmpty
                  ? AppColors.error
                  : AppColors.accent,
              onTap: () => _tabController.animateTo(2),
            ),
            // Card: swap requests
            _metricCard(
              label: 'Swap Requests',
              value: '${_swapRequests.length}',
              icon: Icons.swap_horiz_rounded,
              color: AppColors.primary,
            ),
            // Card: scheduled sessions
            _metricCard(
              label: 'Scheduled Sessions',
              value: '${_sessions.length}',
              icon: Icons.event_available_outlined,
              color: AppColors.accent,
            ),
            // Card: ratings. Tapping it opens the Audit & Reviews tab
            _metricCard(
              label: 'Verified Ratings',
              value: '${_ratings.length}',
              icon: Icons.star_outline_rounded,
              color: AppColors.accent,
              onTap: () => _tabController.animateTo(3),
            ),
          ],
        ),
        const SizedBox(height: 20),
        // Card that lists the security controls
        Container(
          padding: const EdgeInsets.all(18),
          decoration: AppColors.card(radius: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Heading of the card, with a shield icon
              Row(
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Active Platform Security Controls',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // One line with a tick for each control
              const _SecurityCheckRow(
                'Server-enforced email verification gate',
              ),
              const _SecurityCheckRow(
                'Private users/{uid} isolated from publicProfiles',
              ),
              const _SecurityCheckRow(
                'Suspended accounts blocked on Firestore rules',
              ),
              const _SecurityCheckRow(
                'Mutual skill compatibility validated server-side',
              ),
              const _SecurityCheckRow(
                'Chat & scheduling locked to accepted participants',
              ),
              const _SecurityCheckRow(
                'Completed-session immutable ratings (1 per session)',
              ),
              const _SecurityCheckRow(
                'Append-only immutable Admin Audit Trail',
              ),
              const _SecurityCheckRow(
                'Owner-scoped Storage uploads (image/*, <= 5 MiB)',
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// One number card: icon, big number and label.
  Widget _metricCard({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
    VoidCallback? onTap,
  }) {
    return SizedBox(
      width: 168,
      // Makes the card tappable
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        // The card's background and border
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: AppColors.card(radius: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 10),
              // The big number
              Text(
                value,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              // The label below it
              Text(
                label,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tab 2: reports sent by students.
  Widget _buildReportsTab() {
    final visibleReports = _showOpenReportsOnly
        ? _reports
              .where(
                (r) =>
                    r.status == SecurityReportStatus.open ||
                    r.status == SecurityReportStatus.reviewing,
              )
              .toList(growable: false)
        : _reports;

    return Column(
      children: [
        // Filter buttons: Open or All
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            children: [
              // "Open" filter
              ChoiceChip(
                label: const Text('Open'),
                selected: _showOpenReportsOnly,
                onSelected: (_) => setState(() => _showOpenReportsOnly = true),
              ),
              const SizedBox(width: 8),
              // "All" filter
              ChoiceChip(
                label: Text('All (${_reports.length})'),
                selected: !_showOpenReportsOnly,
                onSelected: (_) => setState(() => _showOpenReportsOnly = false),
              ),
            ],
          ),
        ),
        Expanded(
          child: visibleReports.isEmpty
              // Message when there are no reports
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No security reports in this view.',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                )
              // The list of reports
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: visibleReports.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final report = visibleReports[index];
                    final isTargetSuspended =
                        _suspensionByUid(report.targetUid) != null;
                    // One report card
                    return Container(
                      key: ValueKey('adminReport-${report.id}'),
                      padding: const EdgeInsets.all(16),
                      decoration: AppColors.card(radius: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Top row: category, status and date
                          Row(
                            children: [
                              _pill(report.category.label, AppColors.error),
                              const SizedBox(width: 8),
                              _pill(
                                report.status.name.toUpperCase(),
                                report.status == SecurityReportStatus.open
                                    ? AppColors.accent
                                    : AppColors.accent,
                              ),
                              const Spacer(),
                              // Date of the report
                              Text(
                                _formatDate(report.createdAt),
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          // Who was reported
                          Text(
                            'Target: ${_displayName(report.targetUid)}',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          // Who sent the report
                          Text(
                            'Reported by: ${_displayName(report.reporterUid)}',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          // What the student wrote
                          Text(
                            report.reason,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                          if (report.resolutionNote != null) ...[
                            const SizedBox(height: 8),
                            // Note the admin left when closing it
                            Text(
                              'Resolution: ${report.resolutionNote}',
                              style: TextStyle(
                                color: AppColors.accent,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          // Action buttons
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (report.status == SecurityReportStatus.open ||
                                  report.status ==
                                      SecurityReportStatus.reviewing) ...[
                                // "Resolve" button
                                ElevatedButton.icon(
                                  onPressed: _actionInFlight
                                      ? null
                                      : () => _resolveReport(
                                          report,
                                          SecurityReportStatus.resolved,
                                        ),
                                  icon: const Icon(Icons.check, size: 16),
                                  label: const Text('Resolve'),
                                ),
                                // "Dismiss" button
                                OutlinedButton(
                                  onPressed: _actionInFlight
                                      ? null
                                      : () => _resolveReport(
                                          report,
                                          SecurityReportStatus.dismissed,
                                        ),
                                  child: const Text('Dismiss'),
                                ),
                              ],
                              if (!isTargetSuspended &&
                                  report.targetUid != _service.currentUserUid)
                                // "Suspend Target" button
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.error,
                                  ),
                                  onPressed: _actionInFlight
                                      ? null
                                      : () => _suspendStudent(report.targetUid),
                                  icon: const Icon(
                                    Icons.block_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Suspend Target'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Tab 3: every student, with search and moderation buttons.
  Widget _buildUsersTab() {
    final filtered = _profiles
        .where((student) {
          if (_userQuery.isEmpty) return true;
          final hay =
              '${student.name} ${student.department} ${student.id ?? ''}'
                  .toLowerCase();
          return hay.contains(_userQuery);
        })
        .toList(growable: false);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          // Search box
          child: TextField(
            controller: _userSearchController,
            style: TextStyle(color: AppColors.textPrimary),
            onChanged: (val) =>
                setState(() => _userQuery = val.trim().toLowerCase()),
            decoration: InputDecoration(
              hintText: 'Search students by name, department, or UID...',
              hintStyle: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
              prefixIcon: Icon(Icons.search, color: AppColors.primary),
              filled: true,
              fillColor: AppColors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: AppColors.border),
              ),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              // Message when nobody matches the search
              ? Center(
                  child: Text(
                    'No matching student profiles.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              // The list of students
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final student = filtered[index];
                    final uid = student.id ?? '';
                    final suspension = _suspensionByUid(uid);
                    final isSelf = uid == _service.currentUserUid;
                    // One student card
                    return Container(
                      key: ValueKey('adminUser-$uid'),
                      padding: const EdgeInsets.all(14),
                      decoration: AppColors.card(radius: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Photo, name and status
                          Row(
                            children: [
                              // Profile photo
                              UserAvatar(
                                name: student.name,
                                image: student.image,
                                radius: 22,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Name
                                    Text(
                                      student.name,
                                      style: TextStyle(
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                      ),
                                    ),
                                    // Department and user ID
                                    Text(
                                      student.department,
                                      style: TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _pill(
                                suspension != null ? 'SUSPENDED' : 'ACTIVE',
                                suspension != null
                                    ? AppColors.error
                                    : AppColors.accent,
                              ),
                            ],
                          ),
                          if (suspension != null) ...[
                            const SizedBox(height: 8),
                            // Why the student is suspended
                            Text(
                              'Suspension reason: ${suspension.reason}',
                              style: TextStyle(
                                color: AppColors.error,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          if (!isSelf && uid.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            // Action buttons; hidden on the admin's own card
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (suspension != null)
                                  // "Reinstate" button, for a suspended student
                                  OutlinedButton.icon(
                                    onPressed: _actionInFlight
                                        ? null
                                        : () => _unsuspendStudent(uid),
                                    icon: const Icon(
                                      Icons.lock_open_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Reinstate'),
                                  )
                                else
                                  // "Suspend" button, for an active student
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.danger,
                                      foregroundColor: AppColors.onPrimary,
                                    ),
                                    onPressed: _actionInFlight
                                        ? null
                                        : () => _suspendStudent(uid),
                                    icon: const Icon(
                                      Icons.block_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Suspend'),
                                  ),
                                // "Remove Profile" button
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.error,
                                  ),
                                  onPressed: _actionInFlight
                                      ? null
                                      : () => _removeProfile(student),
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 16,
                                  ),
                                  label: const Text('Remove Profile'),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Tab 4: what admins did, then all ratings.
  Widget _buildAuditAndRatingsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Heading: audit log
        Text(
          'Immutable Admin Audit Log',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        if (_auditLogs.isEmpty)
          // Message when the log is empty
          Container(
            padding: const EdgeInsets.all(16),
            decoration: AppColors.card(radius: 14),
            child: Text(
              'No admin actions recorded yet.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          )
        else
          for (final log in _auditLogs.take(25))
            // One card for each admin action
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: AppColors.card(radius: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Action name and date
                  Row(
                    children: [
                      _pill(log.action, AppColors.accent),
                      const Spacer(),
                      // Date
                      Text(
                        _formatDate(log.createdAt),
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // Who or what it was about
                  Text(
                    'Target: ${_displayName(log.targetId)}',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  // The reason that was given
                  Text(
                    log.details,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 22),
        // Heading: ratings
        Text(
          'Session Ratings Moderation',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        if (_ratings.isEmpty)
          // Message when there are no ratings
          Container(
            padding: const EdgeInsets.all(16),
            decoration: AppColors.card(radius: 14),
            child: Text(
              'No session ratings submitted yet.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          )
        else
          for (final rating in _ratings.take(25))
            // One card for each rating
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: AppColors.card(radius: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Stars, then who rated whom
                  Row(
                    children: [
                      _pill('${rating.rating}/5 ★', AppColors.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        // Reviewer → reviewed student
                        child: Text(
                          '${_displayName(rating.reviewerUid)} → ${_displayName(rating.revieweeUid)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (rating.comment != null && rating.comment!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    // The written comment
                    Text(
                      rating.comment!,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    // "Remove Rating" button
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.error,
                      ),
                      onPressed: _actionInFlight
                          ? null
                          : () => _removeRating(rating),
                      icon: const Icon(Icons.delete_outline, size: 16),
                      label: const Text('Remove Rating'),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  /// Small rounded label, such as a status.
  Widget _pill(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: 0.5)),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold),
    ),
  );
}

/// One line with a tick in the list of security controls.
class _SecurityCheckRow extends StatelessWidget {
  const _SecurityCheckRow(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      // Tick icon and text side by side
      child: Row(
        children: [
          Icon(Icons.check_circle_rounded, color: AppColors.primary, size: 16),
          const SizedBox(width: 8),
          Expanded(
            // Text of the control
            child: Text(
              label,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
