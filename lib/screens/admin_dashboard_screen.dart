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
        backgroundColor: AppColors.cardBg,
        content: Text(
          message,
          style: TextStyle(
            color: isError ? AppColors.accentPink : AppColors.accentCyan,
          ),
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
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.cardBorder),
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              subtitle,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              maxLines: 3,
              maxLength: 500,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: hintText,
                hintStyle: const TextStyle(color: AppColors.textMuted),
                filled: true,
                fillColor: const Color(0xFF131230),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: destructive
                  ? Colors.redAccent
                  : AppColors.primary,
              foregroundColor: Colors.white,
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
    return FutureBuilder<bool>(
      future: _adminCheckFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(title: const Text('Admin Security Center')),
            body: const Center(
              child: CircularProgressIndicator(color: AppColors.accentCyan),
            ),
          );
        }

        if (snapshot.data != true) {
          return _buildAccessDenied();
        }

        final openCount = _reports
            .where((r) => r.status == SecurityReportStatus.open)
            .length;

        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            leading: IconButton(
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
            title: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.admin_panel_settings_outlined,
                  color: AppColors.accentCyan,
                  size: 22,
                ),
                SizedBox(width: 8),
                Text(
                  'Admin Security Center',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                ),
              ],
            ),
            bottom: TabBar(
              controller: _tabController,
              isScrollable: true,
              indicatorColor: AppColors.accentCyan,
              labelColor: AppColors.accentCyan,
              unselectedLabelColor: AppColors.textMuted,
              tabs: [
                const Tab(text: 'Overview'),
                Tab(text: openCount > 0 ? 'Reports ($openCount)' : 'Reports'),
                Tab(text: 'Users (${_profiles.length})'),
                const Tab(text: 'Audit & Reviews'),
              ],
            ),
          ),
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

  Widget _buildAccessDenied() {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Admin Security Center')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 440),
            padding: const EdgeInsets.all(24),
            decoration: AppColors.glassBoxDecoration(radius: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.shield_outlined,
                  color: AppColors.accentPink,
                  size: 52,
                ),
                const SizedBox(height: 14),
                const Text(
                  'Admin Access Restricted',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'This dashboard is enforced by server-side Firebase Security Rules and is only accessible to authorized platform administrators.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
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

  Widget _buildOverviewTab(int openReports) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _metricCard(
              label: 'Verified Profiles',
              value: '${_profiles.length}',
              icon: Icons.people_outline,
              color: AppColors.accentCyan,
              onTap: () => _tabController.animateTo(2),
            ),
            _metricCard(
              label: 'Open Reports',
              value: '$openReports',
              icon: Icons.flag_outlined,
              color: openReports > 0
                  ? AppColors.accentPink
                  : AppColors.accentCyan,
              onTap: () => _tabController.animateTo(1),
            ),
            _metricCard(
              label: 'Suspended Accounts',
              value: '${_suspensions.length}',
              icon: Icons.block_rounded,
              color: _suspensions.isNotEmpty
                  ? Colors.redAccent
                  : AppColors.accentGold,
              onTap: () => _tabController.animateTo(2),
            ),
            _metricCard(
              label: 'Swap Requests',
              value: '${_swapRequests.length}',
              icon: Icons.swap_horiz_rounded,
              color: AppColors.primaryLight,
            ),
            _metricCard(
              label: 'Scheduled Sessions',
              value: '${_sessions.length}',
              icon: Icons.event_available_outlined,
              color: AppColors.accentGold,
            ),
            _metricCard(
              label: 'Verified Ratings',
              value: '${_ratings.length}',
              icon: Icons.star_outline_rounded,
              color: AppColors.accentGold,
              onTap: () => _tabController.animateTo(3),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: AppColors.glassBoxDecoration(radius: 18),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    color: AppColors.accentCyan,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Active Platform Security Controls',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 12),
              _SecurityCheckRow('Server-enforced email verification gate'),
              _SecurityCheckRow(
                'Private users/{uid} isolated from publicProfiles',
              ),
              _SecurityCheckRow(
                'Suspended accounts blocked on Firestore rules',
              ),
              _SecurityCheckRow(
                'Mutual skill compatibility validated server-side',
              ),
              _SecurityCheckRow(
                'Chat & scheduling locked to accepted participants',
              ),
              _SecurityCheckRow(
                'Completed-session immutable ratings (1 per session)',
              ),
              _SecurityCheckRow('Append-only immutable Admin Audit Trail'),
              _SecurityCheckRow(
                'Owner-scoped Storage uploads (image/*, <= 5 MiB)',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _metricCard({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
    VoidCallback? onTap,
  }) {
    return SizedBox(
      width: 168,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: AppColors.glassBoxDecoration(radius: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 10),
              Text(
                value,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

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
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('Open'),
                selected: _showOpenReportsOnly,
                onSelected: (_) => setState(() => _showOpenReportsOnly = true),
              ),
              const SizedBox(width: 8),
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
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No security reports in this view.',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: visibleReports.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final report = visibleReports[index];
                    final isTargetSuspended =
                        _suspensionByUid(report.targetUid) != null;
                    return Container(
                      key: ValueKey('adminReport-${report.id}'),
                      padding: const EdgeInsets.all(16),
                      decoration: AppColors.glassBoxDecoration(radius: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _pill(
                                report.category.label,
                                AppColors.accentPink,
                              ),
                              const SizedBox(width: 8),
                              _pill(
                                report.status.name.toUpperCase(),
                                report.status == SecurityReportStatus.open
                                    ? AppColors.accentGold
                                    : AppColors.accentCyan,
                              ),
                              const Spacer(),
                              Text(
                                _formatDate(report.createdAt),
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Target: ${_displayName(report.targetUid)}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            'Reported by: ${_displayName(report.reporterUid)}',
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            report.reason,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                          if (report.resolutionNote != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Resolution: ${report.resolutionNote}',
                              style: const TextStyle(
                                color: AppColors.accentCyan,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (report.status == SecurityReportStatus.open ||
                                  report.status ==
                                      SecurityReportStatus.reviewing) ...[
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
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.redAccent,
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
          child: TextField(
            controller: _userSearchController,
            style: const TextStyle(color: Colors.white),
            onChanged: (val) =>
                setState(() => _userQuery = val.trim().toLowerCase()),
            decoration: InputDecoration(
              hintText: 'Search students by name, department, or UID...',
              hintStyle: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 13,
              ),
              prefixIcon: const Icon(Icons.search, color: AppColors.accentCyan),
              filled: true,
              fillColor: const Color(0x80161536),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.cardBorder),
              ),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                    'No matching student profiles.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final student = filtered[index];
                    final uid = student.id ?? '';
                    final suspension = _suspensionByUid(uid);
                    final isSelf = uid == _service.currentUserUid;
                    return Container(
                      key: ValueKey('adminUser-$uid'),
                      padding: const EdgeInsets.all(14),
                      decoration: AppColors.glassBoxDecoration(radius: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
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
                                    Text(
                                      student.name,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                      ),
                                    ),
                                    Text(
                                      student.department,
                                      style: const TextStyle(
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
                                    ? Colors.redAccent
                                    : AppColors.accentCyan,
                              ),
                            ],
                          ),
                          if (suspension != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Suspension reason: ${suspension.reason}',
                              style: const TextStyle(
                                color: AppColors.accentPink,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          if (!isSelf && uid.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (suspension != null)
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
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.redAccent,
                                      foregroundColor: Colors.white,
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
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.accentPink,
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

  Widget _buildAuditAndRatingsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Immutable Admin Audit Log',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        if (_auditLogs.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: AppColors.glassBoxDecoration(radius: 14),
            child: const Text(
              'No admin actions recorded yet.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          )
        else
          for (final log in _auditLogs.take(25))
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: AppColors.glassBoxDecoration(radius: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _pill(log.action, AppColors.accentCyan),
                      const Spacer(),
                      Text(
                        _formatDate(log.createdAt),
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Target: ${_displayName(log.targetId)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    log.details,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 22),
        const Text(
          'Session Ratings Moderation',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        if (_ratings.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: AppColors.glassBoxDecoration(radius: 14),
            child: const Text(
              'No session ratings submitted yet.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          )
        else
          for (final rating in _ratings.take(25))
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: AppColors.glassBoxDecoration(radius: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _pill('${rating.rating}/5 ★', AppColors.accentGold),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${_displayName(rating.reviewerUid)} → ${_displayName(rating.revieweeUid)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (rating.comment != null && rating.comment!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      rating.comment!,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.redAccent,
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

class _SecurityCheckRow extends StatelessWidget {
  const _SecurityCheckRow(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            color: AppColors.accentCyan,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
