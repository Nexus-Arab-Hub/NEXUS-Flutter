import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../utils/bounded_concurrency.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/nexus_ui/nexus_ui.dart';

/// Result of a grading action from the grade sheet.
class _GradeSheetResult {
  final double grade;
  final String feedback;

  const _GradeSheetResult({required this.grade, required this.feedback});
}

/// Filter tabs for the submissions list (All / Graded / Not Graded).
enum _SubmissionTab { all, graded, notGraded }

/// Submission Management page (ADMIN / MODERATOR only) — fully connected.
///
/// API (per the Bruno collection "Nexus APIs - 4"):
///   • GET  /api/v1/tasks/{id}/submissions?page=1&page_size=N
///                                                → list every student
///                                                submission (grader only)
///   • POST /api/v1/submissions/{id}/grade       → grade a submission
///                                                `{ "grade": 95.0,
///                                                   "feedback": "..." }`
///   • GET  /api/v1/workspaces/{id}/assets/{id}  → presigned download URL
///                                                for any attachment
///                                                (fetched in-app, then
///                                                opened with the system
///                                                viewer — same flow as the
///                                                user photo)
/// Status shown: SUBMITTED / RETURNED (amber) / GRADED (green) / DRAFT.
/// Tapping a card opens the grade sheet (score 0..task.points + feedback).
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

class _SubmissionManagementScreenState
    extends State<SubmissionManagementScreen> {
  late final WorkspaceService _service;
  final CoalescedUpdate _photoRefresh = CoalescedUpdate();

  List<TaskSubmission> _submissions = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _page = 1;
  bool _grading = false;
  String? _error;

  /// Real member names: user_id → display name (POST /users/summaries).
  final Map<String, String> _names = {};

  /// Real member photos: user_id → bytes. Missing = default profile icon.
  final Map<String, Uint8List> _photos = {};

  /// Submission ids whose details we already fetched (GET /submissions/{id})
  /// to complete attachments the list endpoint may omit.
  final Set<String> _detailsFetched = {};

  int get _totalCount => _submissions.length;

  /// Number of graded submissions (for the "Graded" stat card).
  int get _gradedCount => _submissions.where((s) => s.isGraded).length;

  _SubmissionTab _tab = _SubmissionTab.all;

  /// The submissions shown for the active filter tab.
  List<TaskSubmission> get _filteredSubmissions {
    switch (_tab) {
      case _SubmissionTab.all:
        return List<TaskSubmission>.from(_submissions);
      case _SubmissionTab.graded:
        return _submissions.where((s) => s.isGraded).toList();
      case _SubmissionTab.notGraded:
        return _submissions.where((s) => !s.isGraded).toList();
    }
  }

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    _load();
  }

  @override
  void dispose() {
    _photoRefresh.dispose();
    _service.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Data (GET /tasks/{id}/submissions, paged)
  // ---------------------------------------------------------------------------

  Future<void> _load() async {
    setState(() {
      if (_submissions.isEmpty) _loading = true;
      _error = null;
    });
    // Pull-to-refresh retries the per-submission details fetch (attachments).
    _detailsFetched.clear();
    try {
      final res =
          await _service.listSubmissions(widget.task.id, page: 1, pageSize: 50);
      if (!mounted) return;
      setState(() {
        _submissions = res.submissions;
        _hasMore = res.hasMore;
        _page = 1;
        _loading = false;
      });
      // Best-effort enrichment: real names and full attachments.
      // Never blocks the list from showing.
      _enrich();
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load submissions.';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final res = await _service.listSubmissions(
        widget.task.id,
        page: _page + 1,
        pageSize: 50,
      );
      if (!mounted) return;
      setState(() {
        _submissions = [..._submissions, ...res.submissions];
        _hasMore = res.hasMore;
        _page += 1;
        _loadingMore = false;
      });
      _enrich();
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      _showMessage('Could not load more submissions.');
    }
  }

  // ---------------------------------------------------------------------------
  // Enrichment: who submitted + full attachments
  // ---------------------------------------------------------------------------

  /// Fills in, best-effort (each part swallows its own errors):
  ///  1. real display names  → POST /users/summaries (one batch request)
  ///  2. full attachments    → GET /submissions/{id} when the list omitted them
  Future<void> _enrich() async {
    // 1) Names for users we don't know yet.
    final missing = _submissions
        .map((s) => s.userId.trim())
        .where((id) => id.isNotEmpty && !_names.containsKey(id))
        .toSet()
        .toList();
    if (missing.isNotEmpty) {
      try {
        final more = await _service.getUserNamesBatch(missing);
        if (!mounted) return;
        setState(() => _names.addAll(more));
      } catch (_) {
        // Names stay "Student" — not fatal.
      }
    }

    // 2) Full attachments via GET /submissions/{id} (only when missing).
    final needDetails = [
      for (final s in _submissions)
        if (s.id.trim().isNotEmpty &&
            s.attachments.isEmpty &&
            !_detailsFetched.contains(s.id))
          s,
    ];
    _loadPhotos();
    if (needDetails.isEmpty) return;

    final details = <String, TaskSubmission>{};
    await mapWithConcurrency(needDetails, (TaskSubmission s) async {
      try {
        final d = await _service.getSubmission(s.id);
        // Only after a SUCCESSFUL fetch do we stop retrying this id;
        // a transient failure is retried on the next load/refresh.
        _detailsFetched.add(s.id);
        if (d.attachments.isNotEmpty) {
          details[s.id] = d;
        }
      } catch (_) {
        // Keep the (empty) list version — retried on next refresh.
      }
    });
    if (!mounted) return;
    setState(() {
      _submissions = [
        for (final s in _submissions)
          details.containsKey(s.id)
              ? s.copyWith(attachments: details[s.id]!.attachments)
              : s,
      ];
    });
    _loadPhotos();
  }

  Future<void> _loadPhotos() async {
    final ids = _submissions
        .map((s) => s.userId.trim())
        .where((id) => id.isNotEmpty && !_photos.containsKey(id))
        .toSet()
        .toList();
    if (ids.isEmpty) return;

    await mapWithConcurrency(ids, (String id) async {
      try {
        final bytes = await _service.fetchUserAvatarBytes(id);
        if (!mounted || bytes == null || bytes.isEmpty) return;
        _photos[id] = bytes;
        // Photos arriving together cause one rebuild, not one each.
        _photoRefresh.schedule(() {
          if (mounted) setState(() {});
        });
      } catch (_) {}
    });
  }

  /// Display name for a submission: the payload's own name, then the
  /// batch lookup, then a neutral placeholder.
  String _displayName(TaskSubmission s) {
    final own = s.userName.trim();
    if (own.isNotEmpty) return own;
    final resolved = _names[s.userId.trim()];
    if (resolved != null && resolved.trim().isNotEmpty) return resolved.trim();
    return 'Student';
  }

  // ---------------------------------------------------------------------------
  // Grading (POST /submissions/{id}/grade)
  // ---------------------------------------------------------------------------

  Future<void> _openGradeSheet(TaskSubmission submission) async {
    final result = await showModalBottomSheet<_GradeSheetResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(
        alpha: NexusScope.of(context).isDark ? .5 : .22,
      ),
      builder: (context) => _GradeSubmissionSheet(
        submission: submission,
        studentName: _displayName(submission),
        maxGrade: widget.task.points,
        onDownload: _downloadAttachment,
      ),
    );

    if (result == null || !mounted) return;

    setState(() => _grading = true);
    try {
      final graded = await _service.gradeSubmission(
        submissionId: submission.id,
        grade: result.grade,
        feedback: result.feedback,
      );
      if (!mounted) return;
      setState(() {
        final index = _submissions.indexWhere((s) => s.id == submission.id);
        if (index != -1) {
          // The response may omit attachments / names — merge with the
          // copy we already had so the card loses nothing.
          final current = _submissions[index];
          _submissions[index] = graded.copyWith(
            attachments: graded.attachments.isEmpty
                ? current.attachments
                : graded.attachments,
          );
        }
        _grading = false;
      });
      _showMessage('Submission graded.');
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _grading = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _grading = false);
      _showMessage('Could not grade the submission.');
    }
  }

  // ---------------------------------------------------------------------------
  // Attachment download (presigned URL → bytes → system viewer)
  // ---------------------------------------------------------------------------

  Future<void> _downloadAttachment(SubmissionAttachment attachment) async {
    final assetId = attachment.assetId.trim();
    if (assetId.isEmpty) {
      _showMessage('This file has no asset id yet.');
      return;
    }
    try {
      final info = await _service.getWorkspaceAssetDownload(
        workspaceId: widget.workspace.id,
        assetId: assetId,
      );
      if (!mounted) return;
      if (info == null || info.url.isEmpty) {
        _showMessage('Could not resolve the download link.');
        return;
      }
      final bytes = await _service.fetchPresignedBytes(info.url);
      if (!mounted) return;

      final fileName = _safeFileName(info);
      final file = File('${Directory.systemTemp.path}/$fileName');
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;

      final result = await OpenFilex.open(file.path);
      if (mounted && result.type != ResultType.done) {
        _showMessage(
          'Downloaded to ${file.path}\n'
          'Could not open it automatically '
          '(${result.message.isEmpty ? 'unknown error' : result.message}).',
        );
      }
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not download the file.');
    }
  }

  String _safeFileName(WorkspaceAssetDownload info) {
    var name = info.fileName.trim().isEmpty
        ? info.assetId
        : info.fileName.trim();
    name = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    if (!name.contains('.')) {
      final ext = _extensionForType(info.fileType);
      if (ext.isNotEmpty) name = '$name.$ext';
    }
    return name;
  }

  String _extensionForType(String mime) {
    switch (mime.toLowerCase()) {
      case 'application/pdf':
        return 'pdf';
      case 'application/msword':
        return 'doc';
      case 'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
        return 'docx';
      case 'application/vnd.ms-powerpoint':
        return 'ppt';
      case 'application/vnd.openxmlformats-officedocument.presentationml.presentation':
        return 'pptx';
      case 'application/vnd.ms-excel':
        return 'xls';
      case 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet':
        return 'xlsx';
      case 'text/plain':
        return 'txt';
      case 'text/csv':
        return 'csv';
      case 'text/markdown':
        return 'md';
      case 'image/jpeg':
        return 'jpg';
      case 'image/png':
        return 'png';
      case 'image/gif':
        return 'gif';
      case 'image/webp':
        return 'webp';
      case 'application/zip':
        return 'zip';
      default:
        return '';
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showNexusSnack(context, message);
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  static const List<_SubmissionTab> _tabOrder = [
    _SubmissionTab.all,
    _SubmissionTab.graded,
    _SubmissionTab.notGraded,
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          bottom: false,
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            final top = RiseIn(
              offsetY: 8,
              child: NexusTopRow(
                title: 'Submission management',
                subtitle: widget.task.points > 0
                    ? '${widget.task.title} · ${widget.task.points} points'
                    : widget.task.title,
                onBack: () => Navigator.pop(context),
                trailing: const [CurrentUserAvatar(radius: 20)],
              ),
            );

            if (_loading) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Column(
                  children: [top, const Expanded(child: NexusLoader())],
                ),
              );
            }

            if (_error != null && _submissions.isEmpty) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Column(
                  children: [
                    top,
                    Expanded(
                      child: Center(
                        child: NexusErrorCard(
                          title: 'Could not load submissions',
                          message: _error!,
                          onRetry: _load,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            final submissions = _filteredSubmissions;
            return RefreshIndicator(
              color: p.primary,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                children: [
                  top,
                  const SizedBox(height: 18),
                  RiseIn(
                    delay: const Duration(milliseconds: 60),
                    child: _heroHeader(),
                  ),
                  const SizedBox(height: 16),
                  RiseIn(
                    delay: const Duration(milliseconds: 120),
                    child: NexusSegmentedTabs(
                      labels: const ['All', 'Graded', 'Not graded'],
                      selected: _tabOrder.indexOf(_tab),
                      onChanged: (i) => setState(() => _tab = _tabOrder[i]),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (submissions.isEmpty)
                    RiseIn(
                      child: _emptySubmissions(
                        _submissions.isEmpty ? null : _tab,
                      ),
                    )
                  else
                    for (var i = 0; i < submissions.length; i++)
                      Padding(
                        key: ValueKey('submission-${submissions[i].id}'),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: RiseIn(
                          delay: Duration(
                            milliseconds: (150 + i * 60).clamp(0, 600),
                          ),
                          offsetY: 12,
                          child: _submissionCard(submissions[i]),
                        ),
                      ),
                  if (_hasMore) ...[
                    const SizedBox(height: 4),
                    NexusGlassButton(
                      label: 'Load more',
                      loading: _loadingMore,
                      onPressed: _loadingMore ? null : _loadMore,
                    ),
                  ],
                ],
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _heroHeader() {
    final total = _totalCount;
    final graded = _gradedCount;
    final share = total == 0 ? 0.0 : graded / total;
    return NexusHeroCard(
      child: Row(
        children: [
          NexusProgressRing(
            value: share,
            size: 84,
            center: Text(
              '${(share * 100).round()}%',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(child: _heroStat('$total', 'Total submissions')),
          const SizedBox(width: 10),
          Expanded(child: _heroStat('$graded', 'Graded')),
        ],
      ),
    );
  }

  Widget _heroStat(String value, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: nexusOnHero,
          ),
        ),
      ],
    );
  }

  /// Empty state tuned to the active tab (or the whole list when [tab] is
  /// null, i.e. no submissions at all).
  Widget _emptySubmissions(_SubmissionTab? tab) {
    final String heading;
    final String body;
    switch (tab) {
      case _SubmissionTab.graded:
        heading = 'No graded submissions';
        body = 'Submissions you grade will appear here.';
        break;
      case _SubmissionTab.notGraded:
        heading = 'No ungraded submissions';
        body = 'All submissions have been graded.';
        break;
      case _SubmissionTab.all:
      case null:
        heading = 'No submissions yet';
        body =
            'Student submissions will appear here once they\'ve been submitted.';
        break;
    }
    return NexusEmptyCard(
      icon: Icons.inbox_outlined,
      tone: NexusTone.blue,
      title: heading,
      text: body,
    );
  }

  Widget _submissionCard(TaskSubmission submission) {
    final p = NexusScope.of(context);
    final studentName = _displayName(submission);
    final chip = _statusChip(submission);
    final hasFeedback = submission.isGraded &&
        submission.feedback.trim().isNotEmpty;

    return PressScale(
      enabled: !_grading,
      pressedScale: .98,
      child: GestureDetector(
        onTap: _grading ? null : () => _openGradeSheet(submission),
        behavior: HitTestBehavior.opaque,
        child: GlassSurface(
          radius: 24,
          padding: const EdgeInsets.all(16),
          interactive: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _avatar(submission.userId, studentName),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          studentName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.strong(p),
                        ),
                        Text(
                          _statusSubtitle(submission),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.cap(p),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  chip,
                ],
              ),
              if (hasFeedback) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: p.isDark
                            ? const Color(0x55E0466A)
                            : const Color(0xFFF6DCDF),
                        width: 3,
                      ),
                    ),
                  ),
                  child: Text(
                    '“${submission.feedback.trim()}”',
                    style: NexusText.body(p).copyWith(
                      fontSize: 13,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: submission.attachments.isEmpty
                        ? Text('No attachments', style: NexusText.cap(p))
                        : Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final attach in submission.attachments)
                                _attachmentChip(attach),
                            ],
                          ),
                  ),
                  const SizedBox(width: 8),
                  NexusButton(
                    label: submission.isGraded ? 'Regrade' : 'Grade',
                    leadingIcon: submission.isGraded
                        ? Icons.refresh_rounded
                        : Icons.edit_note_rounded,
                    tone: NexusButtonTone.soft,
                    compact: true,
                    onPressed:
                        _grading ? null : () => _openGradeSheet(submission),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _statusSubtitle(TaskSubmission submission) {
    if (submission.isGraded) {
      final at = submission.gradedAt ?? submission.submittedAt;
      return at != null ? 'Graded ${_formatDateTime(at)}' : 'Graded';
    }
    if (submission.isReturned) {
      final at = submission.submittedAt;
      return at != null ? 'Returned • submitted ${_formatDateTime(at)}' : 'Returned';
    }
    final at = submission.submittedAt;
    return at != null ? 'Submitted ${_formatDateTime(at)}' : 'Submitted';
  }

  Widget _avatar(String userId, String name) {
    final bytes = _photos[userId.trim()];
    return NexusPersonAvatar(
      initials: nexusInitials(name),
      tone: nexusToneFor(userId),
      image: bytes != null ? Image.memory(bytes, fit: BoxFit.cover) : null,
    );
  }

  Widget _statusChip(TaskSubmission submission) {
    final String status = submission.status.toUpperCase();
    return switch (status) {
      'GRADED' => NexusToneChip(
          label: 'Graded: ${_formatGrade(submission.grade, widget.task.points)}',
          tone: NexusTone.mint,
        ),
      'RETURNED' => const NexusToneChip(label: 'Returned', tone: NexusTone.amber),
      'DRAFT' => const NexusToneChip(label: 'Draft', tone: NexusTone.neutral),
      _ => const NexusToneChip(label: 'Submitted', tone: NexusTone.blue),
    };
  }

  /// Real attachment chip: tap to download (presigned URL → bytes → viewer).
  Widget _attachmentChip(SubmissionAttachment attachment) {
    final p = NexusScope.of(context);
    final (IconData icon, Color _) =
        _iconForAttachment(attachment.fileType, attachment.fileName);
    final c = nexusToneColors(NexusTone.neutral, p);
    return GestureDetector(
      onTap: _grading ? null : () => _downloadAttachment(attachment),
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: c.fg),
            const SizedBox(width: 5),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(
                attachment.fileName.isEmpty ? 'File' : attachment.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: c.fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet used to grade a single submission.
///
/// Backend mapping: `POST /api/v1/submissions/{id}/grade` with
/// `grade` (0 <= grade <= task.points) and optional `feedback`.
class _GradeSubmissionSheet extends StatefulWidget {
  final TaskSubmission submission;

  /// Resolved member name (payload → users/summaries → 'Student').
  final String studentName;

  final int maxGrade;
  final void Function(SubmissionAttachment attachment) onDownload;

  const _GradeSubmissionSheet({
    required this.submission,
    required this.studentName,
    required this.maxGrade,
    required this.onDownload,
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
      text: widget.submission.grade > 0
          ? widget.submission.grade.toStringAsFixed(0)
          : '',
    );
    if (widget.submission.feedback.trim().isNotEmpty) {
      _feedbackController.text = widget.submission.feedback.trim();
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
    final name = _studentName(submission);
    final typed = _gradeController.text.trim().isNotEmpty;
    final invalid = typed && !_canSubmit && widget.maxGrade > 0;
    final g = _parsedGrade() ?? 0;
    final share = widget.maxGrade > 0 && !invalid ? g / widget.maxGrade : 0.0;

    return NexusSheetFrame(
      child: Builder(builder: (context) {
        final p = NexusScope.of(context);
        final chip = switch (submission.status.toUpperCase()) {
          'GRADED' => const NexusToneChip(label: 'Graded', tone: NexusTone.mint),
          'RETURNED' =>
            const NexusToneChip(label: 'Returned', tone: NexusTone.amber),
          'DRAFT' => const NexusToneChip(label: 'Draft', tone: NexusTone.neutral),
          _ => const NexusToneChip(label: 'Submitted', tone: NexusTone.blue),
        };
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NexusSheetHeader(
              title: 'Grade submission',
              onClose: () => Navigator.pop(context),
            ),
            const SizedBox(height: 16),
            GlassSurface(
              radius: 20,
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  NexusPersonAvatar(
                    initials: nexusInitials(name),
                    tone: nexusToneFor(submission.userId),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.strong(p),
                        ),
                        Text(
                          'Submitted ${_formatDateTime(submission.submittedAt ?? DateTime.now())}',
                          style: NexusText.cap(p),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  chip,
                ],
              ),
            ),
            const SizedBox(height: 16),
            NexusField(
              label: 'Attachments',
              child: submission.attachments.isEmpty
                  ? Text('No attachments.', style: NexusText.small(p))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < submission.attachments.length; i++) ...[
                          if (i > 0) const SizedBox(height: 8),
                          _gradeAttachmentTile(submission.attachments[i]),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            NexusField(
              label: 'Score',
              error: invalid
                  ? 'Enter a valid grade from 0 to ${widget.maxGrade}.'
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NexusInput(
                    controller: _gradeController,
                    hintText: 'Enter score',
                    big: true,
                    error: invalid,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    suffix: Text(
                      '/ ${widget.maxGrade}',
                      style: NexusText.title(p).copyWith(color: p.ink2),
                    ),
                  ),
                  const SizedBox(height: 10),
                  NexusBar(value: share),
                ],
              ),
            ),
            const SizedBox(height: 16),
            NexusField(
              label: 'Feedback comments',
              child: NexusArea(
                controller: _feedbackController,
                hintText: 'Add constructive feedback...',
                minLines: 3,
                maxLines: 6,
              ),
            ),
            if (widget.maxGrade <= 0) ...[
              const SizedBox(height: 12),
              const NexusStatusStrip(
                text: 'This task has no points configured — a score cannot '
                    'be submitted until the task has points.',
                tone: NexusTone.amber,
                icon: Icons.info_outline_rounded,
              ),
            ],
            const SizedBox(height: 20),
            NexusButton(
              label: 'Submit grade',
              leadingIcon: Icons.check_rounded,
              onPressed: _canSubmit ? _submit : null,
            ),
          ],
        );
      }),
    );
  }

  String _studentName(TaskSubmission submission) {
    final resolved = widget.studentName.trim();
    if (resolved.isNotEmpty) return resolved;
    final own = submission.userName.trim();
    return own.isEmpty ? 'Student' : own;
  }

  Widget _gradeAttachmentTile(SubmissionAttachment attachment) {
    final (IconData icon, Color _) = _iconForAttachment(
      attachment.fileType,
      attachment.fileName,
    );
    final name = attachment.fileName.isEmpty ? 'File' : attachment.fileName;
    final size = nexusFileSize(attachment.fileSize);
    return NexusFileTile(
      name: name,
      icon: icon,
      caption: size,
      onTap: () => widget.onDownload(attachment),
      trailing: NexusSmallIconButton(
        icon: Icons.download_rounded,
        tooltip: 'Download $name',
        onPressed: () => widget.onDownload(attachment),
      ),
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
    '${_months[d.month - 1]} ${d.day}, ${_hour12(d.hour)}:${_two(d.minute)} ${_ampm(d.hour)}';

String _formatGrade(double grade, int maxGrade) {
  final g = grade.toStringAsFixed(0);
  return maxGrade > 0 ? '$g/$maxGrade' : g;
}

/// Icon + color for an attachment, by mime type or file name. Top-level so
/// both the submission card and the grade sheet can use it.
(IconData, Color) _iconForAttachment(String fileType, String fileName) {
  final type = fileType.toLowerCase();
  final lower = fileName.toLowerCase();
  final name = lower.isEmpty ? type : lower;

  if (name.contains('.pdf') || type.contains('pdf')) {
    return (Icons.picture_as_pdf_outlined, const Color(0xFF7D0418));
  }
  if (name.contains('.zip') ||
      name.contains('.rar') ||
      name.contains('.7z') ||
      name.contains('compressed')) {
    return (Icons.folder_zip_outlined, const Color(0xFF7D0418));
  }
  if (name.contains('.png') ||
      name.contains('.jpg') ||
      name.contains('.jpeg') ||
      name.contains('.gif') ||
      name.contains('.webp') ||
      name.contains('.svg') ||
      type.contains('image')) {
    return (Icons.image_outlined, const Color(0xFF2F6F8F));
  }
  if (name.contains('.doc') ||
      type.contains('word') ||
      type.contains('msword')) {
    return (Icons.description_outlined, const Color(0xFF2F6F8F));
  }
  if (name.contains('.xls') ||
      name.contains('.csv') ||
      type.contains('excel') ||
      type.contains('spreadsheet')) {
    return (Icons.table_chart_outlined, const Color(0xFF2F6F8F));
  }
  if (name.contains('.ppt') ||
      type.contains('powerpoint') ||
      type.contains('presentation')) {
    return (Icons.slideshow_outlined, const Color(0xFF2F6F8F));
  }
  if (type.contains('audio') ||
      name.contains('.mp3') ||
      name.contains('.wav')) {
    return (Icons.audiotrack_outlined, const Color(0xFF2F6F8F));
  }
  if (type.contains('video') ||
      name.contains('.mp4') ||
      name.contains('.mov')) {
    return (Icons.movie_outlined, const Color(0xFF2F6F8F));
  }
  if (name.contains('.txt') ||
      name.contains('.md') ||
      type.contains('text')) {
    return (Icons.article_outlined, const Color(0xFF2F6F8F));
  }
  if (name.startsWith('http')) {
    return (Icons.link_rounded, const Color(0xFF2F6F8F));
  }
  return (Icons.insert_drive_file_outlined, const Color(0xFF7D0418));
}
