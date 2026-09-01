import 'package:flutter/material.dart';

import '../models/workspace_model.dart';

/// An attachment on the member's submission. API mapping:
/// `submission.attachments[].file_name`; sent as `{asset_id, file_type,
/// file_name, file_size}` on POST/PUT.
class _SubmissionAttachment {
  final String fileName;
  final IconData icon;
  final Color color;

  const _SubmissionAttachment({
    required this.fileName,
    required this.icon,
    required this.color,
  });
}

/// The member's own submission for a task.
/// Backend: `GET /api/v1/tasks/{id}/submissions/me`. Grading fields
/// (grade / feedback / graded_at) are omitted until the task is graded.
class _MemberSubmission {
  final String status; // 'SUBMITTED' | 'GRADED'
  final DateTime submittedAt;
  final DateTime? gradedAt;
  final double? grade;
  final double maxGrade;
  final String? feedback;
  final String note;
  final List<_SubmissionAttachment> attachments;

  const _MemberSubmission({
    required this.status,
    required this.submittedAt,
    this.gradedAt,
    this.grade,
    required this.maxGrade,
    this.feedback,
    this.note = '',
    this.attachments = const [],
  });

  bool get isGraded => status.toUpperCase() == 'GRADED';
}

/// A task material/attachment shown in the "Attachments" section.
class _TaskMaterial {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool showDownload;

  const _TaskMaterial({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.showDownload = false,
  });
}

/// Result returned to the Tasks list when this page pops, so the parent can
/// keep the task's submission state in sync.
class MemberSubmissionResult {
  final bool changed;
  final String status;

  const MemberSubmissionResult({required this.changed, required this.status});
}

/// Member Submission Management — the member's OWN submission for a task,
/// styled to match the reference "Task Details" member submission UI.
///
/// Layout (reference): hero badges (Delivered / No due date / Points / Public)
/// + title, description card, Attachments, "My Work" upload box, "Note" field,
/// and a full-width Submit Task button.
///
/// Per the `api.yml` (Submissions) the member may only:
///   - Submit a new submission            → POST /tasks/{id}/submissions (≥1 attachment)
///   - View their own submission          → GET  /tasks/{id}/submissions/me
///   - View submission details            → GET  /submissions/{id}
///   - Update / resubmit the submission   → PUT  /submissions/{id} (replaces attachments)
///
/// There is NO `DELETE /submissions/{id}` endpoint, so NO delete functionality.
/// The member never sees other members' submissions, submission count cards,
/// the grade sheet, or any grading controls (grader-only).
///
/// Update rule: submission exists && status != GRADED && now < task.deadline.
/// Otherwise read-only ("Locked — Deadline Passed").
///
/// This is Flutter-only (no backend): the submission is local mock state.
class MemberSubmissionManagementScreen extends StatefulWidget {
  final WorkspaceModel workspace;
  final WorkspaceTask task;

  const MemberSubmissionManagementScreen({
    super.key,
    required this.workspace,
    required this.task,
  });

  @override
  State<MemberSubmissionManagementScreen> createState() =>
      _MemberSubmissionManagementScreenState();
}

class _MemberSubmissionManagementScreenState
    extends State<MemberSubmissionManagementScreen> {
  final TextEditingController _noteController = TextEditingController();
  _MemberSubmission? _submission;

  @override
  void initState() {
    super.initState();
    // Seed from the task's current submission state (mock data).
    if (widget.task.submitted) {
      _submission = _buildMockSubmission();
      _noteController.text = _submission?.note ?? '';
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Derived state
  // -------------------------------------------------------------------------

  DateTime? get _deadline => widget.task.deadline;

  bool get _pastDeadline {
    final d = _deadline;
    if (d == null) return false;
    return DateTime.now().isAfter(d);
  }

  bool get _hasSubmission => _submission != null;

  bool get _isGraded => _submission?.isGraded ?? false;

  /// May update/resubmit only when a submission exists, not graded,
  /// and before the deadline.
  bool get _canResubmit => _hasSubmission && !_isGraded && !_pastDeadline;

  /// May create a brand-new submission only before the deadline.
  bool get _canSubmit => !_hasSubmission && !_pastDeadline;

  bool get _isLocked => _pastDeadline || _isGraded;

  String _deadlineText() => _deadline == null
      ? 'No due date'
      : (_pastDeadline
          ? 'Due ${_formatDateTime(_deadline!)} (passed)'
          : 'Due ${_formatDateTime(_deadline!)}');

  String _pointsText() => widget.task.points > 0
      ? '${widget.task.points} Points'
      : '0 Points';

  String _visibilityText() =>
      widget.task.visibility.toUpperCase() == 'PRIVATE' ? 'Private' : 'Public';

  // -------------------------------------------------------------------------
  // Actions
  // -------------------------------------------------------------------------

  Future<void> _openSubmissionSheet() async {
    final isResubmit = _hasSubmission;
    final result = await showModalBottomSheet<List<_SubmissionAttachment>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _SubmissionSheet(
        title: isResubmit ? 'Resubmit Submission' : 'Submit Submission',
        initialAttachments:
            isResubmit ? (_submission?.attachments ?? const []) : const [],
      ),
    );

    if (result == null || !mounted) return;

    setState(() {
      _submission = _MemberSubmission(
        status: 'SUBMITTED',
        submittedAt: _submission?.submittedAt ?? DateTime.now(),
        maxGrade:
            widget.task.points > 0 ? widget.task.points.toDouble() : 0.0,
        note: _noteController.text.trim(),
        attachments: result,
      );
    });

    _showMessage(isResubmit ? 'Submission resubmitted.' : 'Submission submitted.');

    Navigator.pop(
      context,
      const MemberSubmissionResult(changed: true, status: 'SUBMITTED'),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // -------------------------------------------------------------------------
  // Mock submission seed
  // -------------------------------------------------------------------------

  _MemberSubmission _buildMockSubmission() {
    final status = widget.task.submissionStatus.toUpperCase() == 'GRADED'
        ? 'GRADED'
        : 'SUBMITTED';
    final max = widget.task.points > 0 ? widget.task.points.toDouble() : 0.0;
    return _MemberSubmission(
      status: status,
      submittedAt: widget.task.deliveredAt ?? DateTime.now(),
      gradedAt:
          status == 'GRADED' ? DateTime.now().subtract(const Duration(hours: 2)) : null,
      grade: status == 'GRADED' ? max * 0.95 : null,
      maxGrade: max,
      feedback: status == 'GRADED'
          ? 'Excellent work! Clean and well documented.'
          : null,
      note: 'Added the updated Figma tokens and the final prototype link.',
      attachments: const [
        _SubmissionAttachment(
          fileName: 'solution_v1.zip',
          icon: Icons.picture_as_pdf_outlined,
          color: Color(0xFF7D0418),
        ),
        _SubmissionAttachment(
          fileName: 'Figma Prototype',
          icon: Icons.link_rounded,
          color: Color(0xFF2F6F8F),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF1A1C1E)),
          onPressed: () => Navigator.pop(context),
        ),
        title: Stack(
          alignment: Alignment.center,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Image.asset(
                'assets/images/logo.jpeg',
                height: 30,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            const Text(
              'Task Details',
              style: TextStyle(
                color: Color(0xFF1A1C1E),
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          _hero(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _descriptionCard(),
                const SizedBox(height: 20),
                _attachmentsSection(),
                const SizedBox(height: 20),
                if (!_hasSubmission)
                  _notSubmittedView()
                else
                  _submittedView(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Hero header (matches reference)
  // -------------------------------------------------------------------------

  Widget _hero() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1D262E).withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _metaBadge(
                text: 'Delivered',
                background: const Color(0xFFE9E8EB),
                foreground: const Color(0xFF556066),
              ),
              _metaBadge(
                text: _deadlineText(),
                icon: Icons.schedule_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
              _metaBadge(
                text: _pointsText(),
                icon: Icons.star_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
              _metaBadge(
                text: _visibilityText(),
                icon: Icons.public_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            widget.task.title,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1C1E),
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaBadge({
    required String text,
    IconData? icon,
    required Color background,
    required Color foreground,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Description + task Attachments
  // -------------------------------------------------------------------------

  Widget _descriptionCard() {
    final description = widget.task.description.trim().isEmpty
        ? 'No description provided for this task.'
        : widget.task.description;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        description,
        style: const TextStyle(
          fontSize: 14,
          height: 1.5,
          color: Color(0xFF1D262E),
        ),
      ),
    );
  }

  List<_TaskMaterial> get _materials => const [
        _TaskMaterial(
          title: 'Rubric_ Evaluation.pdf',
          subtitle: '2.4 MB',
          icon: Icons.picture_as_pdf_outlined,
          color: Color(0xFF7D0418),
          showDownload: true,
        ),
        _TaskMaterial(
          title: 'Reading List Week 4',
          subtitle: 'External Link',
          icon: Icons.link_rounded,
          color: Color(0xFF2F6F8F),
        ),
      ];

  Widget _attachmentsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Attachments',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1A1C1E),
          ),
        ),
        const SizedBox(height: 10),
        for (final material in _materials) ...[
          _materialTile(material),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _materialTile(_TaskMaterial material) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(material.icon, size: 20, color: material.color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  material.title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1C1E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  material.subtitle,
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF838786)),
                ),
              ],
            ),
          ),
          if (material.showDownload)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Icon(Icons.download_outlined,
                  size: 20, color: Color(0xFF55575C)),
            ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // NOT submitted — upload box + note + submit (matches reference)
  // -------------------------------------------------------------------------

  Widget _notSubmittedView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'My Work',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1A1C1E),
          ),
        ),
        const SizedBox(height: 10),
        _uploadBox(),
        const SizedBox(height: 20),
        _noteSection(),
        const SizedBox(height: 16),
        if (_canSubmit)
          _primaryButton(label: 'Submit Task', onPressed: _openSubmissionSheet)
        else
          _lockedHint(),
      ],
    );
  }

  Widget _uploadBox() {
    return Container(
      width: double.infinity,
      height: 150,
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFE0B4B0),
          width: 1.4,
          style: BorderStyle.solid,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(
              color: Color(0xFF7D0418),
              shape: BoxShape.circle,
            ),
            child:
                const Icon(Icons.upload_file_rounded, size: 22, color: Colors.white),
          ),
          const SizedBox(height: 12),
          const Text(
            'Upload Submission',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1A1C1E),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Drag files here or tap to\nbrowse your device.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Color(0xFF838786), height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _noteSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Note',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: Color(0xFF1A1C1E),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _noteController,
          minLines: 3,
          maxLines: 5,
          decoration: InputDecoration(
            hintText: 'Add a note for your instructor...',
            hintStyle: const TextStyle(color: Color(0xFF9AA0A6), fontSize: 14),
            filled: true,
            fillColor: const Color(0xFFF3F4F6),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Already submitted — details + resubmit / read-only
  // -------------------------------------------------------------------------

  Widget _submittedView() {
    final submission = _submission!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _lockBanner(),
        const SizedBox(height: 16),
        const Text(
          'My Submission',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1A1C1E),
          ),
        ),
        const SizedBox(height: 10),
        _submissionCard(submission),
        const SizedBox(height: 20),
        if (_canResubmit)
          _primaryButton(
            label: 'Resubmit / Update Submission',
            onPressed: _openSubmissionSheet,
          )
        else if (_isLocked)
          _lockedHint(),
        if (submission.isGraded) ...[
          const SizedBox(height: 16),
          const Text(
            'Grade & Feedback',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1A1C1E),
            ),
          ),
          const SizedBox(height: 10),
          _gradeSection(submission),
        ],
      ],
    );
  }

  Widget _lockBanner() {
    final bool graded = _isGraded;
    final bool locked = _pastDeadline;
    final String title;
    final String subtitle;
    final Color bg;
    final Color fg;
    final IconData icon;

    if (graded) {
      title = 'Graded';
      subtitle = 'This submission has been graded and is now read-only.';
      bg = const Color(0xFFDCEFDD);
      fg = const Color(0xFF2E7D32);
      icon = Icons.check_circle_outline_rounded;
    } else if (locked) {
      title = 'Locked — Deadline Passed';
      subtitle = 'The deadline has passed. This submission is now read-only.';
      bg = const Color(0xFFEEEDEF);
      fg = const Color(0xFF556066);
      icon = Icons.lock_outline_rounded;
    } else {
      title = 'Submitted';
      subtitle = 'You can resubmit or update your work before the deadline.';
      bg = const Color(0xFFE9E8EB);
      fg = const Color(0xFF556066);
      icon = Icons.schedule_rounded;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12.5, color: fg),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _submissionCard(_MemberSubmission submission) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'You',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A1C1E),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Submitted ${_formatDateTime(submission.submittedAt)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF838786),
                      ),
                    ),
                  ],
                ),
              ),
              _statusChip(submission),
            ],
          ),
          if (submission.attachments.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final attach in submission.attachments)
                  _attachmentChip(attach),
              ],
            ),
          ],
          if (submission.note.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Note',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF556066),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              submission.note,
              style:
                  const TextStyle(fontSize: 13, color: Color(0xFF343D46), height: 1.4),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(_MemberSubmission submission) {
    final graded = submission.isGraded;
    final Color bg = graded ? const Color(0xFFDCEFDD) : const Color(0xFFE9E8EB);
    final Color fg = graded ? const Color(0xFF2E7D32) : const Color(0xFF556066);
    final IconData icon =
        graded ? Icons.check_circle_outline_rounded : Icons.schedule_rounded;

    final String text = graded
        ? 'GRADED: ${_formatGrade(submission.grade, submission.maxGrade)}'
        : 'SUBMITTED';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _gradeSection(_MemberSubmission submission) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${submission.grade != null ? submission.grade!.toStringAsFixed(0) : '–'}/${submission.maxGrade.toStringAsFixed(0)}',
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1C1E),
            ),
          ),
          if (submission.feedback != null &&
              submission.feedback!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '"${submission.feedback}"',
              style: const TextStyle(
                fontSize: 13,
                fontStyle: FontStyle.italic,
                color: Color(0xFF556066),
                height: 1.4,
              ),
            ),
          ],
          if (submission.gradedAt != null) ...[
            const SizedBox(height: 8),
            Text(
              'Graded ${_formatDateTime(submission.gradedAt!)}',
              style: const TextStyle(fontSize: 12, color: Color(0xFF838786)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _attachmentChip(_SubmissionAttachment attachment) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(attachment.icon, size: 15, color: attachment.color),
          const SizedBox(width: 6),
          Text(
            attachment.fileName,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Color(0xFF343D46),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lockedHint() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFEEEDEF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        children: [
          Icon(Icons.lock_outline_rounded, size: 18, color: Color(0xFF556066)),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'The deadline has passed. You can no longer submit or edit your work.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF556066)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _primaryButton({required String label, required VoidCallback onPressed}) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF7D0418),
          foregroundColor: Colors.white,
          elevation: 0,
          shape: const StadiumBorder(),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  String _formatGrade(double? grade, double maxGrade) {
    final g = grade?.toStringAsFixed(0) ?? '–';
    final m = maxGrade.toStringAsFixed(0);
    return '$g/$m';
  }
}

/// Bottom sheet used to submit or resubmit a submission (choose attachments).
///
/// Backend mapping:
///   - Submit: POST /tasks/{id}/submissions  { attachments: [...] } (≥1)
///   - Update: PUT  /submissions/{id}        { attachments: [...] } (≥1)
class _SubmissionSheet extends StatefulWidget {
  final String title;
  final List<_SubmissionAttachment> initialAttachments;

  const _SubmissionSheet({
    required this.title,
    this.initialAttachments = const [],
  });

  @override
  State<_SubmissionSheet> createState() => _SubmissionSheetState();
}

class _SubmissionSheetState extends State<_SubmissionSheet> {
  late final List<_SubmissionAttachment> _attachments;
  int _counter = 1;

  @override
  void initState() {
    super.initState();
    _attachments = List.of(widget.initialAttachments);
    _counter = _attachments.length + 1;
  }

  void _addFile() {
    setState(() {
      _attachments.add(
        _SubmissionAttachment(
          fileName: 'solution_v$_counter.pdf',
          icon: Icons.picture_as_pdf_outlined,
          color: const Color(0xFF7D0418),
        ),
      );
      _counter++;
    });
  }

  void _removeAt(int index) {
    setState(() {
      _attachments.removeAt(index);
    });
  }

  /// At least one attachment is required before submit/update is allowed.
  bool get _canConfirm => _attachments.isNotEmpty;

  void _confirm() {
    Navigator.pop(context, List.of(_attachments));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFFFAF9FC),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle
            Container(
              margin: const EdgeInsets.only(top: 12),
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD6D6DB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A1C1E),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded,
                        color: Color(0xFF55575C)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                children: [
                  const Text(
                    'Attachments',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1A1C1E),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_attachments.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'No files attached yet. Add at least one to continue.',
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(fontSize: 13, color: Color(0xFF838786)),
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < _attachments.length; i++)
                          _editableChip(i),
                      ],
                    ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _addFile,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add attachment'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF7D0418),
                      side: const BorderSide(color: Color(0xFFC9CDD1)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _canConfirm ? _confirm : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7D0418),
                    disabledBackgroundColor: const Color(0xFFE3C4C7),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    widget.title.contains('Resubmit') ? 'Resubmit' : 'Submit',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _editableChip(int index) {
    final attachment = _attachments[index];
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(attachment.icon, size: 15, color: attachment.color),
          const SizedBox(width: 6),
          Text(
            attachment.fileName,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Color(0xFF343D46),
            ),
          ),
          InkWell(
            onTap: () => _removeAt(index),
            borderRadius: BorderRadius.circular(6),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.close_rounded,
                  size: 16, color: Color(0xFFB42335)),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _two(int n) => n.toString().padLeft(2, '0');

String _ampm(int hour) => hour >= 12 ? 'PM' : 'AM';

int _hour12(int hour) {
  final h = hour % 12;
  return h == 0 ? 12 : h;
}

String _formatDateTime(DateTime d) =>
    '${_months[d.month - 1]} ${d.day}, ${_hour12(d.hour)}:${_two(d.minute)} ${_ampm(d.hour)}';
