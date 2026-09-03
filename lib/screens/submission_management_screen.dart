import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';

/// Result of a grading action from the grade sheet.
class _GradeSheetResult {
  final double grade;
  final String feedback;

  const _GradeSheetResult({required this.grade, required this.feedback});
}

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
///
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

  List<TaskSubmission> _submissions = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _page = 1;
  bool _grading = false;
  String? _error;

  /// Real member names: user_id → display name (POST /users/summaries).
  final Map<String, String> _names = {};

  /// The member's note (private comment to the admins): user_id → text.
  /// Fetched once from the task's comments — staff see private comments.
  Map<String, String> _notesByUser = {};
  bool _notesLoaded = false;

  /// Submission ids whose details we already fetched (GET /submissions/{id})
  /// to complete attachments the list endpoint may omit.
  final Set<String> _detailsFetched = {};

  int get _totalCount => _submissions.length;

  int get _submittedCount =>
      _submissions.where((s) => !s.isGraded).length;

  int get _gradedCount => _submissions.where((s) => s.isGraded).length;

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    _load();
  }

  @override
  void dispose() {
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
      // Best-effort enrichment: real names, notes (private comments),
      // and full attachments. Never blocks the list from showing.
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
  // Enrichment: who submitted + their note + full attachments
  // ---------------------------------------------------------------------------

  /// Fills in, best-effort (each part swallows its own errors):
  ///  1. real display names  → POST /users/summaries (one batch request)
  ///  2. the member's note   → the task's private comments (staff sees them)
  ///  3. full attachments    → GET /submissions/{id} when the list omitted them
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

    // 2) Notes / private comments — fetched once.
    if (!_notesLoaded) {
      _notesLoaded = true;
      try {
        final comments = await _service.listTaskComments(widget.task.id);
        final notes = <String, String>{};
        final latestAt = <String, DateTime>{};
        for (final c in comments) {
          if (!c.isPrivate) continue;
          final uid = c.userId.trim();
          final text = c.content.trim();
          if (uid.isEmpty || text.isEmpty) continue;
          final at = c.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          if (!latestAt.containsKey(uid) || at.isAfter(latestAt[uid]!)) {
            latestAt[uid] = at;
            notes[uid] = text;
          }
        }
        if (!mounted) return;
        setState(() => _notesByUser = notes);
      } catch (_) {
        // Notes hidden / unavailable — the cards just show no note box.
      }
    }

    // 3) Full attachments via GET /submissions/{id} (only when missing).
    final needDetails = [
      for (final s in _submissions)
        if (s.id.trim().isNotEmpty &&
            s.attachments.isEmpty &&
            !_detailsFetched.contains(s.id))
          s,
    ];
    if (needDetails.isEmpty) return;
    _detailsFetched.addAll(needDetails.map((s) => s.id));

    final details = <String, TaskSubmission>{};
    await Future.wait(needDetails.map((s) async {
      try {
        final d = await _service.getSubmission(s.id);
        if (d.id.trim().isNotEmpty && d.attachments.isNotEmpty) {
          details[s.id] = d;
        }
      } catch (_) {
        // Keep the (empty) list version — not fatal.
      }
    }));
    if (!mounted) return;
    setState(() {
      _submissions = [
        for (final s in _submissions)
          details.containsKey(s.id)
              ? s.copyWith(attachments: details[s.id]!.attachments)
              : s,
      ];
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

  /// The member's note (private comment) for a submission, if any.
  String _noteFor(TaskSubmission s) {
    final text = _notesByUser[s.userId.trim()];
    return text == null ? '' : text.trim();
  }

  // ---------------------------------------------------------------------------
  // Grading (POST /submissions/{id}/grade)
  // ---------------------------------------------------------------------------

  Future<void> _openGradeSheet(TaskSubmission submission) async {
    final result = await showModalBottomSheet<_GradeSheetResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _GradeSubmissionSheet(
        submission: submission,
        studentName: _displayName(submission),
        note: _noteFor(submission),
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
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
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
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF7D0418)),
            )
          : _error != null && _submissions.isEmpty
              ? _errorView()
              : Column(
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

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.cloud_off_outlined,
                size: 40, color: Color(0xFFC7CBD0)),
            const SizedBox(height: 14),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: Color(0xFF556066)),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _load,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7D0418),
                foregroundColor: Colors.white,
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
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

    return RefreshIndicator(
      onRefresh: _load,
      color: const Color(0xFF7D0418),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        itemCount: _submissions.length + (_hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _submissions.length) {
            return _loadMoreTile();
          }
          final submission = _submissions[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _submissionCard(submission),
          );
        },
      ),
    );
  }

  Widget _loadMoreTile() {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Center(
        child: _loadingMore
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF7D0418),
                ),
              )
            : TextButton(
                onPressed: _loadMore,
                child: const Text(
                  'Load more',
                  style: TextStyle(
                    color: Color(0xFF7D0418),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _submissionCard(TaskSubmission submission) {
    final studentName = _displayName(submission);
    final note = _noteFor(submission);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: _grading ? null : () => _openGradeSheet(submission),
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
                  _avatar(studentName),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          studentName,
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
                            fontSize: 12,
                            color: Color(0xFF838786),
                          ),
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
              // The note the member wrote at submission time (a PRIVATE
              // comment to the admins) — visible to staff, amber box.
              if (note.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFE7CC),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.lock_outline_rounded,
                        size: 15,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Note to the instructor: "$note"',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFB45309),
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (submission.isGraded &&
                  submission.feedback.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '"${submission.feedback.trim()}"',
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

  Widget _avatar(String name) {
    return CircleAvatar(
      radius: 20,
      backgroundColor: const Color(0xFF7D0418),
      child: Text(
        name.trim().isEmpty || name == 'Student' ? 'S' : name[0].toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
    );
  }

  Widget _statusChip(TaskSubmission submission) {
    final String status = submission.status.toUpperCase();
    final (String text, Color fg, Color bg, IconData icon) = switch (status) {
      'GRADED' => (
          'GRADED: ${_formatGrade(submission.grade, widget.task.points)}',
          const Color(0xFF2E7D32),
          const Color(0xFFDCEFDD),
          Icons.check_circle_outline_rounded,
        ),
      'RETURNED' => (
          'RETURNED',
          const Color(0xFFB45309),
          const Color(0xFFFFE7CC),
          Icons.assignment_return_outlined,
        ),
      'DRAFT' => (
          'DRAFT',
          const Color(0xFF556066),
          const Color(0xFFE9E8EB),
          Icons.edit_note_rounded,
        ),
      _ => (
          'SUBMITTED',
          const Color(0xFF556066),
          const Color(0xFFE9E8EB),
          Icons.schedule_rounded,
        ),
    };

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

  /// Real attachment chip: tap to download (presigned URL → bytes → viewer).
  /// File names are capped at 200px so long names never overflow the card.
  Widget _attachmentChip(SubmissionAttachment attachment) {
    final (IconData icon, Color color) =
        _iconForAttachment(attachment.fileType, attachment.fileName);
    return GestureDetector(
      onTap: _grading ? null : () => _downloadAttachment(attachment),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F3F6),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Text(
                attachment.fileName.isEmpty ? 'File' : attachment.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF343D46),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.download_outlined, size: 12, color: color),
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

  /// The member's note (private comment to the admins), if any.
  final String note;

  final int maxGrade;
  final void Function(SubmissionAttachment attachment) onDownload;

  const _GradeSubmissionSheet({
    required this.submission,
    required this.studentName,
    this.note = '',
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
                          '${_studentName(submission)} • Submitted '
                          '${_formatDateTime(submission.submittedAt ?? DateTime.now())}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF838786),
                          ),
                        ),
                        if (widget.note.trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFE7CC),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.lock_outline_rounded,
                                  size: 14,
                                  color: Color(0xFFB45309),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Note to the instructor: '
                                    '"${widget.note.trim()}"',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFFB45309),
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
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
                  if (widget.maxGrade <= 0) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'This task has no points configured — a score cannot '
                      'be submitted until the task has points.',
                      style: TextStyle(fontSize: 12, color: Color(0xFFB45309)),
                    ),
                  ],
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

  String _studentName(TaskSubmission submission) {
    final resolved = widget.studentName.trim();
    if (resolved.isNotEmpty) return resolved;
    final own = submission.userName.trim();
    return own.isEmpty ? 'Student' : own;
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

  Widget _gradeAttachmentChip(SubmissionAttachment attachment) {
    final (IconData icon, Color color) = _iconForAttachment(
      attachment.fileType,
      attachment.fileName,
    );
    return GestureDetector(
      onTap: () => widget.onDownload(attachment),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F3F6),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 7),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Text(
                attachment.fileName.isEmpty ? 'File' : attachment.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF343D46),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.download_outlined, size: 13, color: color),
          ],
        ),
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
