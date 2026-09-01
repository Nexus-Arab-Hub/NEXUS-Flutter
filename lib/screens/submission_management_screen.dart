import 'package:flutter/material.dart';

import '../models/workspace_model.dart';

/// Submission status. Only the states defined in the Workspace Service
/// documentation are used:
///   - SUBMITTED (initial state after `POST /tasks/{id}/submissions`)
///   - GRADED   (after `POST /submissions/{id}/grade`)
/// "RETURNED" is not documented and is intentionally not implemented.
enum _SubmissionStatus { submitted, graded }

/// A single student submission for a task.
///
/// Backend mapping: `GET /api/v1/tasks/{id}/submissions` returns a list of
/// these objects (ADMIN / MODERATOR only). This is a Flutter-only mock model
/// because there is no callable backend in this project.
class _Submission {
  final String id;
  final String studentName;
  final String studentAvatar;
  final _SubmissionStatus status;
  final DateTime submittedAt;
  final DateTime? gradedAt;
  final double? grade;
  final double maxGrade;
  final String? feedback;
  final List<_SubmissionAttachment> attachments;

  const _Submission({
    required this.id,
    required this.studentName,
    this.studentAvatar = '',
    required this.status,
    required this.submittedAt,
    this.gradedAt,
    this.grade,
    required this.maxGrade,
    this.feedback,
    this.attachments = const [],
  });
}

/// An attachment on a submission. Backend mapping:
/// `submission.attachments[].file_name`.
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

/// Result of a grading action from the grade sheet.
class _GradeSheetResult {
  final double grade;
  final String feedback;

  const _GradeSheetResult({required this.grade, required this.feedback});
}

/// Submission Management page (ADMIN / MODERATOR only).
///
/// Per the Workspace Service documentation (section 4 — Submissions & Grading):
///   - Lists every student submission for a delivered task
///     (`GET /tasks/{id}/submissions`, ADMIN / MODERATOR only).
///   - Shows each submission's status (SUBMITTED / GRADED), submission date,
///     attachments, and (when graded) grade + feedback.
///   - Grades a submission via `POST /submissions/{id}/grade` with
///     `grade` (0 <= grade <= task.points) and optional `feedback`.
///
/// NOT implemented (not in the documentation): search/filter controls, the
/// "RETURNED" state, and a "Return for Revision" action. The screenshot is
/// used as a UI/layout reference only.
///
/// This is Flutter-only (no backend): submissions are local mock state.
class SubmissionManagementScreen extends StatefulWidget {
  final WorkspaceModel workspace;
  final WorkspaceTask task;

  const SubmissionManagementScreen({
    super.key,
    required this.workspace,
    required this.task,
  });

  @override
  State<SubmissionManagementScreen> createState() =>
      _SubmissionManagementScreenState();
}

class _SubmissionManagementScreenState extends State<SubmissionManagementScreen> {
  late final List<_Submission> _submissions;

  @override
  void initState() {
    super.initState();
    _submissions = _buildMockSubmissions();
  }

  List<_Submission> _buildMockSubmissions() {
    final now = DateTime(2026, 10, 24, 23, 59);
    final max = widget.task.points > 0 ? widget.task.points.toDouble() : 30.0;
    const iconPdf = Icons.picture_as_pdf_outlined;
    const iconLink = Icons.link_rounded;

    return [
      _Submission(
        id: 'sub-1',
        studentName: 'Alex Rivera',
        status: _SubmissionStatus.submitted,
        submittedAt: now,
        maxGrade: max,
        attachments: const [
          _SubmissionAttachment(
            fileName: 'Figma_Tokens_v2.pdf',
            icon: iconPdf,
            color: Color(0xFF7D0418),
          ),
          _SubmissionAttachment(
            fileName: 'Figma Prototype',
            icon: iconLink,
            color: Color(0xFF2F6F8F),
          ),
        ],
      ),
      _Submission(
        id: 'sub-2',
        studentName: 'Jordan Chen',
        status: _SubmissionStatus.graded,
        submittedAt: DateTime(2026, 10, 24, 20, 15),
        gradedAt: DateTime(2026, 10, 25, 9, 0),
        grade: 95,
        maxGrade: max,
        feedback:
            'Excellent work on the tonal palette documentation. The handoff notes were very clear.',
        attachments: const [
          _SubmissionAttachment(
            fileName: 'Design_System.pdf',
            icon: iconPdf,
            color: Color(0xFF7D0418),
          ),
        ],
      ),
      _Submission(
        id: 'sub-3',
        studentName: 'Mia Johnson',
        status: _SubmissionStatus.graded,
        submittedAt: DateTime(2026, 10, 24, 18, 30),
        gradedAt: DateTime(2026, 10, 24, 19, 0),
        grade: 78,
        maxGrade: max,
        feedback: 'Solid structure. Please resubmit with the missing PDF.',
        attachments: const [
          _SubmissionAttachment(
            fileName: 'Tokens_Export.zip',
            icon: iconPdf,
            color: Color(0xFF7D0418),
          ),
        ],
      ),
      _Submission(
        id: 'sub-4',
        studentName: 'Noah Patel',
        status: _SubmissionStatus.submitted,
        submittedAt: DateTime(2026, 10, 24, 22, 5),
        maxGrade: max,
        attachments: const [
          _SubmissionAttachment(
            fileName: 'Prototype.zip',
            icon: iconPdf,
            color: Color(0xFF7D0418),
          ),
        ],
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Derived counts (documented states only)
  // ---------------------------------------------------------------------------

  int get _submittedCount => _submissions
      .where((s) => s.status == _SubmissionStatus.submitted)
      .length;

  int get _gradedCount => _submissions
      .where((s) => s.status == _SubmissionStatus.graded)
      .length;

  int get _totalCount => _submissions.length;

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _openGradeSheet(_Submission submission) async {
    final result = await showModalBottomSheet<_GradeSheetResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _GradeSubmissionSheet(
        submission: submission,
        maxGrade: widget.task.points > 0 ? widget.task.points : 0,
      ),
    );

    if (result == null || !mounted) return;

    setState(() {
      final index =
          _submissions.indexWhere((s) => s.id == submission.id);
      if (index != -1) {
        _submissions[index] = _submissions[index].copyWithStatus(
          status: _SubmissionStatus.graded,
          grade: result.grade,
          feedback: result.feedback,
          gradedAt: DateTime.now(),
        );
      }
    });
    _showMessage('Submission graded.');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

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
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
            const Text(
              'Submission Management',
              style: TextStyle(
                color: Color(0xFF1A1C1E),
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: ClipOval(
              child: InkWell(
                onTap: () {},
                child: const CircleAvatar(
                  radius: 16,
                  backgroundImage: AssetImage('assets/images/avatar.jpg'),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _heroHeader(),
          const SizedBox(height: 18),
          _statsRow(),
          const SizedBox(height: 12),
          Expanded(child: _submissionsList()),
        ],
      ),
    );
  }

  Widget _heroHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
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
          Text(
            widget.task.title,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1C1E),
              height: 1.15,
            ),
          ),
          if (widget.task.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              widget.task.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: Color(0xFF838786)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statsRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _statCard(
              label: 'SUBMITTED',
              value: '$_submittedCount/$_totalCount',
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: _statCard(
              label: 'GRADED',
              value: '$_gradedCount',
            ),
          ),
        ],
      ),
    );
  }

  Widget _statCard({required String label, required String value}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: const Color(0xFFEEEDEF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: Color(0xFF556066),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1C1E),
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _submissionsList() {
    if (_submissions.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.inbox_outlined, size: 40, color: Color(0xFFC7CBD0)),
            const SizedBox(height: 14),
            const Text(
              'No submissions yet',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1A1C1E),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Student submissions will appear here once they\'ve been submitted.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      itemCount: _submissions.length,
      itemBuilder: (context, index) {
        final submission = _submissions[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _submissionCard(submission),
        );
      },
    );
  }

  Widget _submissionCard(_Submission submission) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => _openGradeSheet(submission),
        borderRadius: BorderRadius.circular(14),
        child: Container(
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _avatar(submission.studentName),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          submission.studentName,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1A1C1E),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _statusSubtitle(submission),
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF838786)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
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
              if (submission.status == _SubmissionStatus.graded &&
                  submission.feedback != null &&
                  submission.feedback!.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '"${submission.feedback}"',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontStyle: FontStyle.italic,
                    color: Color(0xFF556066),
                    height: 1.4,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _statusSubtitle(_Submission submission) {
    switch (submission.status) {
      case _SubmissionStatus.submitted:
        return 'Submitted ${_formatDateTime(submission.submittedAt)}';
      case _SubmissionStatus.graded:
        final at = submission.gradedAt ?? submission.submittedAt;
        return 'Graded ${_formatDateTime(at)}';
    }
  }

  Widget _avatar(String name) {
    return CircleAvatar(
      radius: 20,
      backgroundColor: const Color(0xFF7D0418),
      child: Text(
        name.isEmpty ? '?' : name[0].toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
    );
  }

  Widget _statusChip(_Submission submission) {
    final bool graded = submission.status == _SubmissionStatus.graded;
    final Color background = graded
        ? const Color(0xFFDCEFDD)
        : const Color(0xFFE9E8EB);
    final Color foreground =
        graded ? const Color(0xFF2E7D32) : const Color(0xFF556066);
    final IconData icon = graded
        ? Icons.check_circle_outline_rounded
        : Icons.schedule_rounded;

    final String text = graded
        ? 'GRADED: ${_formatGrade(submission.grade, submission.maxGrade)}'
        : 'SUBMITTED';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: foreground),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }

  String _formatGrade(double? grade, double maxGrade) {
    final g = grade?.toStringAsFixed(0) ?? '–';
    final m = maxGrade.toStringAsFixed(0);
    return '$g/$m';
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
}

/// Bottom sheet used to grade a single submission.
///
/// Backend mapping: `POST /api/v1/submissions/{id}/grade` with
/// `grade` (0 <= grade <= task.points) and optional `feedback`.
class _GradeSubmissionSheet extends StatefulWidget {
  final _Submission submission;
  final int maxGrade;

  const _GradeSubmissionSheet({
    required this.submission,
    required this.maxGrade,
  });

  @override
  State<_GradeSubmissionSheet> createState() => _GradeSubmissionSheetState();
}

class _GradeSubmissionSheetState extends State<_GradeSubmissionSheet> {
  late final TextEditingController _gradeController;
  final TextEditingController _feedbackController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _gradeController = TextEditingController(
      text: widget.submission.grade != null
          ? widget.submission.grade!.toStringAsFixed(0)
          : '',
    );
    if (widget.submission.feedback != null) {
      _feedbackController.text = widget.submission.feedback!;
    }
  }

  @override
  void dispose() {
    _gradeController.dispose();
    _feedbackController.dispose();
    super.dispose();
  }

  double? _parsedGrade() {
    final raw = _gradeController.text.trim();
    if (raw.isEmpty) return null;
    return double.tryParse(raw);
  }

  bool get _canSubmit {
    final g = _parsedGrade();
    if (g == null || widget.maxGrade <= 0) return false;
    return g >= 0 && g <= widget.maxGrade;
  }

  void _submit() {
    final g = _parsedGrade();
    if (g == null) return;
    Navigator.pop(
      context,
      _GradeSheetResult(grade: g, feedback: _feedbackController.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final submission = widget.submission;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFFFAF9FC),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Grade Submission',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1A1C1E),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${submission.studentName} • Submitted '
                          '${_formatDateTime(submission.submittedAt)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF838786),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: Color(0xFF55575C)),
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
                  _sectionLabel('Attachments'),
                  const SizedBox(height: 8),
                  if (submission.attachments.isEmpty)
                    const Text(
                      'No attachments.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final attach in submission.attachments)
                          _gradeAttachmentChip(attach),
                      ],
                    ),
                  const SizedBox(height: 20),
                  _sectionLabel('Score'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _gradeController,
                          keyboardType: TextInputType.numberWithOptions(
                              decimal: true),
                          onChanged: (_) => setState(() {}),
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w600),
                          decoration: InputDecoration(
                            hintText: 'Enter score',
                            hintStyle: const TextStyle(
                                color: Color(0xFF9AA0A6), fontSize: 15),
                            filled: true,
                            fillColor: const Color(0xFFF3F4F6),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 14),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Text(
                        '/ ${widget.maxGrade}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF556066),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _sectionLabel('Feedback Comments'),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _feedbackController,
                    minLines: 3,
                    maxLines: 6,
                    decoration: InputDecoration(
                      hintText: 'Add constructive feedback...',
                      hintStyle: const TextStyle(
                          color: Color(0xFF9AA0A6), fontSize: 14),
                      filled: true,
                      fillColor: const Color(0xFFF3F4F6),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 14),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _canSubmit ? _submit : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7D0418),
                    disabledBackgroundColor: const Color(0xFFE3C4C7),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Submit Grade',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: Color(0xFF1A1C1E),
      ),
    );
  }

  Widget _gradeAttachmentChip(_SubmissionAttachment attachment) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(attachment.icon, size: 16, color: attachment.color),
          const SizedBox(width: 7),
          Text(
            attachment.fileName,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Color(0xFF343D46),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Extension for immutable status/grading update
// ---------------------------------------------------------------------------

extension on _Submission {
  _Submission copyWithStatus({
    required _SubmissionStatus status,
    double? grade,
    String? feedback,
    DateTime? gradedAt,
  }) {
    return _Submission(
      id: id,
      studentName: studentName,
      studentAvatar: studentAvatar,
      status: status,
      submittedAt: submittedAt,
      gradedAt: gradedAt,
      grade: grade,
      maxGrade: maxGrade,
      feedback: feedback,
      attachments: attachments,
    );
  }
}

// ---------------------------------------------------------------------------
// Formatting helpers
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
    '${_months[d.month - 1]} ${d.day}, ${_two(d.hour)}:${_two(d.minute)} ${_ampm(d.hour)}';
