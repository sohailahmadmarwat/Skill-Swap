import 'package:flutter/material.dart';

import '../models/student.dart';
import '../models/user_session.dart';
import '../services/cloud_firestore_services.dart';
import '../services/user_preferences.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/status_badge.dart';
import '../widgets/user_avatar.dart';
import '../utils/skill_names.dart';

// Screen 8: Send Swap Request Screen ("Request / Connect")
// Demonstrates: StatefulWidget, TextEditingController, UserAvatar fallback,
// Row, Column, Container, Buttons, Icons, and Navigation.
class RequestScreen extends StatefulWidget {
  const RequestScreen({super.key, this.firestoreService});

  final CloudFirestoreService? firestoreService;

  @override
  State<RequestScreen> createState() => _RequestScreenState();
}

class _RequestScreenState extends State<RequestScreen> {
  static const _offeredSkillDropdownKey = ValueKey('offeredSkillDropdown');
  static const _requestedSkillDropdownKey = ValueKey('requestedSkillDropdown');
  static const _sendRequestButtonKey = ValueKey('sendSwapRequestButton');

  final TextEditingController _messageController = TextEditingController();
  Student? _student;
  CloudFirestoreService? _service;
  String? _offeredSkill;
  String? _requestedSkill;
  String? _validationError;
  String? _submissionError;
  bool _routeResolved = false;
  bool _isSubmitting = false;
  bool _submitted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeResolved) return;
    _routeResolved = true;

    final arguments = ModalRoute.of(context)?.settings.arguments;
    if (arguments is! Student) return;

    _student = arguments;
    final offeredSkills = _offeredSkillChoices(arguments);
    final requestedSkills = _requestedSkillChoices(arguments);
    _offeredSkill = offeredSkills.isEmpty ? null : offeredSkills.first;
    _requestedSkill = requestedSkills.isEmpty ? null : requestedSkills.first;
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  List<String> _profileSkills(List<String> skills, String legacySkill) {
    final result = <String>[];
    for (final skill in skills) {
      if (skill.trim().isNotEmpty && !result.contains(skill)) {
        result.add(skill);
      }
    }
    if (result.isEmpty && legacySkill.trim().isNotEmpty) {
      result.add(legacySkill);
    }
    return result;
  }

  List<String> _offeredSkillChoices(Student receiver) {
    final currentTeaching = _profileSkills(
      UserSession.currentUser.teachSkills,
      UserSession.currentUser.teaches,
    );
    final receiverLearning = _profileSkills(
      receiver.learnSkills,
      receiver.wants,
    );
    final currentKeys = skillNameKeys(currentTeaching);
    final receiverKeys = skillNameKeys(receiverLearning);
    return currentTeaching
        .where(
          (skill) =>
              currentKeys.contains(skillNameKey(skill)) &&
              receiverKeys.contains(skillNameKey(skill)),
        )
        .toList(growable: false);
  }

  List<String> _requestedSkillChoices(Student receiver) {
    final currentLearning = _profileSkills(
      UserSession.currentUser.learnSkills,
      UserSession.currentUser.wants,
    );
    final receiverTeaching = _profileSkills(
      receiver.teachSkills,
      receiver.teaches,
    );
    final currentKeys = skillNameKeys(currentLearning);
    final receiverKeys = skillNameKeys(receiverTeaching);
    return currentLearning
        .where(
          (skill) =>
              currentKeys.contains(skillNameKey(skill)) &&
              receiverKeys.contains(skillNameKey(skill)),
        )
        .toList(growable: false);
  }

  String? _availabilityMessage(Student? student) {
    if (student == null) {
      return 'Select a student from Search or a profile to start a request.';
    }
    if (student.id == null || student.id!.trim().isEmpty) {
      return "This student's profile is unavailable. Go back and pick the student again.";
    }
    final uid = UserSession.userId;
    if (uid == null || uid.isEmpty || UserSession.currentUser.id != uid) {
      return 'Sign in with a complete student profile to send a request.';
    }
    if (student.id == uid) {
      return 'You cannot send a swap request to yourself.';
    }
    if (UserPreferences.instance.isBlocked(student.id)) {
      return 'You blocked ${student.name}. Unblock them from their profile to send a request.';
    }
    final current = UserSession.currentUser;
    if (current.teachSkills.isEmpty || current.learnSkills.isEmpty) {
      return 'Add your skills to get matches before sending a request.';
    }
    if (student.teachSkills.isEmpty || student.learnSkills.isEmpty) {
      return '${student.name} has not added their skills yet.';
    }
    if (current.teachSkillsNeedKeyRefresh ||
        current.learnSkillsNeedKeyRefresh) {
      return 'Your profile skills need a quick save before sending requests.';
    }
    if (student.teachSkillsNeedKeyRefresh ||
        student.learnSkillsNeedKeyRefresh) {
      return '${student.name} can\'t receive requests yet.';
    }
    return null;
  }

  bool _hasNoSkills(Student? student) =>
      student != null &&
      UserSession.currentUser.teachSkills.isNotEmpty &&
      UserSession.currentUser.learnSkills.isNotEmpty &&
      (student.teachSkills.isEmpty || student.learnSkills.isEmpty);

  bool _needsOtherProfileRefresh(Student? student) =>
      student != null &&
      !(UserSession.currentUser.teachSkillsNeedKeyRefresh ||
          UserSession.currentUser.learnSkillsNeedKeyRefresh) &&
      (student.teachSkillsNeedKeyRefresh || student.learnSkillsNeedKeyRefresh);

  String _errorMessage(Object error) =>
      friendlyError(error, action: 'send the request');

  bool get _hasUnsentDraft =>
      !_submitted && _messageController.text.trim().isNotEmpty;

  // User control + error prevention: leaving with a typed message asks first.
  Future<void> _leave() async {
    if (_isSubmitting) return;
    if (_hasUnsentDraft) {
      final discard = await showConfirmDialog(
        context,
        title: 'Discard this request?',
        message:
            'Your message has not been sent. If you leave now it will be lost.',
        confirmLabel: 'Discard',
        cancelLabel: 'Keep editing',
      );
      if (!discard || !mounted) return;
    }
    Navigator.pop(context);
  }

  Future<void> _submitRequest(
    Student receiver,
    List<String> offeredChoices,
    List<String> requestedChoices,
  ) async {
    if (_isSubmitting || _submitted) return;

    final offeredSkill = _offeredSkill;
    final requestedSkill = _requestedSkill;
    if (receiver.id == null ||
        !offeredChoices.contains(offeredSkill) ||
        !requestedChoices.contains(requestedSkill)) {
      setState(() {
        _validationError = 'Choose a compatible skill exchange to continue.';
      });
      return;
    }

    final message = _messageController.text.trim();
    if (message.length > 500) {
      setState(() {
        _validationError = 'The message must be 500 characters or fewer.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _validationError = null;
      _submissionError = null;
    });

    try {
      final service =
          widget.firestoreService ?? (_service ??= CloudFirestoreService());
      await service.createSwapRequest(
        receiverUid: receiver.id!,
        offeredSkill: offeredSkill!,
        requestedSkill: requestedSkill!,
        message: message.isEmpty ? null : message,
      );
      if (!mounted) return;
      setState(() {
        _submitted = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Request sent to ${receiver.name}. Status: Pending.'),
          action: SnackBarAction(
            label: 'View',
            onPressed: () => Navigator.pushNamed(context, '/swap-requests'),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submissionError = _errorMessage(error);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Widget _buildSkillDropdown({
    required Key key,
    required List<String> choices,
    required String? selectedSkill,
    required Color accent,
    required ValueChanged<String?>? onChanged,
  }) {
    if (choices.isEmpty) {
      return const Text(
        'No compatible skill listed',
        style: TextStyle(color: AppColors.textMuted, fontSize: 13),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: key,
          value: choices.contains(selectedSkill)
              ? selectedSkill
              : choices.first,
          isExpanded: true,
          dropdownColor: const Color(0xFF1B1942),
          iconEnabledColor: accent,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
          items: choices
              .map(
                (skill) =>
                    DropdownMenuItem<String>(value: skill, child: Text(skill)),
              )
              .toList(growable: false),
          onChanged: onChanged,
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() => AppBar(
    backgroundColor: Colors.transparent,
    elevation: 0,
    centerTitle: true,
    leading: IconButton(
      tooltip: 'Back',
      icon: const Icon(Icons.arrow_back, color: Colors.white),
      onPressed: _leave,
    ),
    title: const Text(
      'Send Swap Request',
      style: TextStyle(
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final student = _student;
    final availabilityMessage = _availabilityMessage(student);
    if (availabilityMessage != null) {
      final otherNeedsRefresh = _needsOtherProfileRefresh(student);
      return Scaffold(
        backgroundColor: Colors.transparent,
        appBar: _buildAppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.swap_horiz_rounded,
                    color: AppColors.textMuted,
                    size: 42,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    availabilityMessage,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                  if (otherNeedsRefresh) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Their profile is from an older version of SkillSwap. Ask them to sign in once, then try again.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (otherNeedsRefresh || _hasNoSkills(_student)) ...[
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: () =>
                          Navigator.pushReplacementNamed(context, '/match'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                      label: const Text('View Ready Matches'),
                    ),
                  ] else ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Navigator.pushNamed(context, '/edit-profile');
                        if (!mounted) return;
                        setState(() {
                          if (_student != null) {
                            final offered = _offeredSkillChoices(_student!);
                            final requested = _requestedSkillChoices(_student!);
                            _offeredSkill = offered.isEmpty
                                ? null
                                : offered.first;
                            _requestedSkill = requested.isEmpty
                                ? null
                                : requested.first;
                          }
                        });
                      },
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Update My Skills'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    final requestStudent = student!;
    final offeredChoices = _offeredSkillChoices(requestStudent);
    final requestedChoices = _requestedSkillChoices(requestStudent);
    final tags = _profileSkills(
      requestStudent.teachSkills,
      requestStudent.teaches,
    );
    final canSubmit =
        offeredChoices.contains(_offeredSkill) &&
        requestedChoices.contains(_requestedSkill) &&
        !_isSubmitting &&
        !_submitted;

    return PopScope(
      canPop: !_hasUnsentDraft && !_isSubmitting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: _buildAppBar(),
        // Primary action pinned to the bottom so it stays within thumb reach.
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: _buildSubmitBar(
            requestStudent,
            offeredChoices,
            requestedChoices,
            canSubmit,
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Student Card Preview
              Container(
                padding: const EdgeInsets.all(16),
                decoration: AppColors.glassBoxDecoration(radius: 18),
                child: Row(
                  children: [
                    UserAvatar(
                      name: requestStudent.name,
                      image: requestStudent.image,
                      radius: 26,
                      showGlow: true,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            requestStudent.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            requestStudent.department,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          // Tags row
                          if (tags.isEmpty)
                            const Text(
                              'No teaching skills listed',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
                              ),
                            )
                          else
                            Wrap(
                              spacing: 6,
                              children: tags.map((skill) {
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.2,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    skill,
                                    style: const TextStyle(
                                      color: AppColors.accentCyan,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Skill Exchange Details Section
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: AppColors.glassBoxDecoration(radius: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // You will teach
                    const Text(
                      'You will teach',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _buildSkillDropdown(
                      key: _offeredSkillDropdownKey,
                      choices: offeredChoices,
                      selectedSkill: _offeredSkill,
                      accent: AppColors.primary,
                      onChanged: _isSubmitting || _submitted
                          ? null
                          : (skill) {
                              if (skill == null) return;
                              setState(() {
                                _offeredSkill = skill;
                                _validationError = null;
                              });
                            },
                    ),
                    const SizedBox(height: 18),

                    // You will learn
                    const Text(
                      'You will learn',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _buildSkillDropdown(
                      key: _requestedSkillDropdownKey,
                      choices: requestedChoices,
                      selectedSkill: _requestedSkill,
                      accent: AppColors.accentPink,
                      onChanged: _isSubmitting || _submitted
                          ? null
                          : (skill) {
                              if (skill == null) return;
                              setState(() {
                                _requestedSkill = skill;
                                _validationError = null;
                              });
                            },
                    ),
                    if (offeredChoices.isEmpty || requestedChoices.isEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'No mutual skill exchange is available from the current profiles.',
                        key: ValueKey('noCompatibleSkills'),
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () =>
                            Navigator.pushNamed(context, '/edit-profile'),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Update my skills to match'),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Personal Message Label
              const Text(
                'Add a personal message (optional)',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),

              // Personal Message Multiline TextField
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0x80161536),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  children: [
                    TextField(
                      key: const ValueKey('requestMessageInput'),
                      controller: _messageController,
                      onChanged: (_) => setState(() {}),
                      maxLines: 4,
                      maxLength: 500,
                      enabled: !_isSubmitting && !_submitted,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: const InputDecoration(
                        hintText: 'Write a note introducing yourself...',
                        hintStyle: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13,
                        ),
                        border: InputBorder.none,
                        counterStyle: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),

              if (_validationError != null || _submissionError != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: AppColors.accentPink,
                      size: 18,
                      semanticLabel: 'Error',
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _validationError ?? _submissionError!,
                        key: const ValueKey('requestErrorMessage'),
                        style: const TextStyle(
                          color: AppColors.accentPink,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (_submitted) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: AppColors.glassBoxDecoration(radius: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.check_circle_outline,
                            color: AppColors.accentCyan,
                            semanticLabel: 'Sent',
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Your swap request was sent to ${requestStudent.name}.',
                              key: const ValueKey('requestSuccessMessage'),
                              style: const TextStyle(
                                color: AppColors.accentCyan,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Row(
                        children: [
                          StatusBadge(AppStatus.pending),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Waiting for them to accept. You can follow it in My Requests.',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      TextButton.icon(
                        key: const ValueKey('viewMyRequestsButton'),
                        onPressed: () => Navigator.pushReplacementNamed(
                          context,
                          '/swap-requests',
                        ),
                        icon: const Icon(Icons.outbox_outlined, size: 18),
                        label: const Text('View My Requests'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSubmitBar(
    Student requestStudent,
    List<String> offeredChoices,
    List<String> requestedChoices,
    bool canSubmit,
  ) {
    final active = canSubmit || _isSubmitting;
    return Row(
      children: [
        if (!_submitted) ...[
          TextButton(
            key: const ValueKey('cancelRequestButton'),
            onPressed: _isSubmitting ? null : _leave,
            child: const Text('Cancel'),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Container(
            height: 52,
            decoration: BoxDecoration(
              gradient: active ? AppColors.primaryGradient : null,
              color: active ? null : const Color(0xFF2B2954),
              borderRadius: BorderRadius.circular(14),
              border: active ? null : Border.all(color: AppColors.cardBorder),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.4),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: ElevatedButton(
              key: _sendRequestButtonKey,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                disabledBackgroundColor: Colors.transparent,
                disabledForegroundColor: AppColors.textSecondary,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: canSubmit
                  ? () => _submitRequest(
                      requestStudent,
                      offeredChoices,
                      requestedChoices,
                    )
                  : null,
              child: _isSubmitting
                  ? const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                            semanticsLabel: 'Sending request',
                          ),
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Sending...',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      _submitted
                          ? 'Request Sent ✓'
                          : _submissionError == null
                          ? 'Send Request'
                          : 'Retry Request',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: active || _submitted
                            ? Colors.white
                            : AppColors.textSecondary,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
