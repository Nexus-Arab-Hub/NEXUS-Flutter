import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';

/// Result returned when a task's details page pops.
///
/// - [delivered]: true when a staff user delivered the task.
/// - [note]: no longer populated — the note is posted to the backend as a
///   PRIVATE comment on the task (POST /tasks/{id}/comments,
///   is_private=true) at submit time, so it does not ride the pop result.
/// - [status]: the member's submission status after submit/update
///   (SUBMITTED / GRADED / RETURNED / DRAFT), so the Tasks list can
///   refresh the card badge on pop.
class TaskDetailsResult {
  final bool delivered;
  final String? note;
  final String? status;

  const TaskDetailsResult({this.delivered = false, this.note, this.status});
}

class _PendingUpload {
  final String name;
  final String mime;
  final Uint8List bytes;

  const _PendingUpload({
    required this.name,
    required this.mime,
    required this.bytes,
  });

  int get size => bytes.length;
}

/// Task Details page — fully connected to the backend.
///
/// MEMBER:
///   • GET  /api/v1/tasks/{id}/submissions/me   → my submission (+ status)
///   • POST /api/v1/tasks/{id}/submissions      → submit (FIRST submission
///                                                ONLY — once submitted this
///                                                page is READ-ONLY; adding /
///                                                removing attachments after
///                                                submitting happens on the
///                                                dedicated Edit-Submission
///                                                screen, member ⋮ menu)
///   • POST /api/v1/tasks/{id}/comments         → the note = PRIVATE comment
///                                                visible to task admins only;
///                                                the note is written ONLY
///                                                before the first submission —
///                                                afterwards it is shown
///                                                read-only (the member's own
///                                                note to the instructor)
///   • POST /api/v1/workspaces/{id}/assets/upload → every attachment
///   • GET  /api/v1/workspaces/{id}/assets/{id} → open/download any file
///                                                (task materials AND the
///                                                member's own submission files)
///
/// STAFF (ADMIN / MODERATOR):
///   • POST /api/v1/tasks/{id}  → deliver / publish
///   • GET download URL for every task material
class TaskDetailsScreen extends StatefulWidget {
  final WorkspaceModel workspace;
  final WorkspaceTask task;
  final bool isStaff;

  const TaskDetailsScreen({
    super.key,
    required this.workspace,
    required this.task,
    required this.isStaff,
  });

  @override
  State<TaskDetailsScreen> createState() => _TaskDetailsScreenState();
}

class _TaskDetailsScreenState extends State<TaskDetailsScreen> {
  final TextEditingController _noteController = TextEditingController();
  late final WorkspaceService _service;

  /// Live copy of the task, refreshed from GET /api/v1/tasks/{id} on open
  /// (the list endpoint may omit materials — details always includes them,
  /// so the Attachments section is never empty when the task has files).
  late WorkspaceTask _task;

  bool _delivering = false;
  bool _delivered = false;

  // Member submission state
  TaskSubmission? _mySubmission;
  bool _loadingSubmission = false;
  bool _submitting = false;
  final List<_PendingUpload> _pending = [];

  /// The note the member wrote when they submitted (posted as a private
  /// comment to the admins). Shown read-only after submission — the note
  /// field is only offered BEFORE the first submission.
  String? _postedNote;

  bool get _isStaff => widget.isStaff;

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    _task = widget.task;
    _delivered = _task.isDelivered;
    _loadTask();
    if (!_isStaff) {
      _loadMySubmission();
    }
  }

  /// GET /api/v1/tasks/{id} — fresh details (materials, delivery state,
  /// deadline, points) so the page shows what the backend says.
  Future<void> _loadTask() async {
    try {
      final fresh = await _service.getTask(widget.task.id);
      if (!mounted) return;
      setState(() {
        _task = fresh;
        _delivered = fresh.isDelivered;
      });
    } catch (_) {
      // Keep the task passed in by the list — worst case it is slightly
      // stale (materials may come from the list response).
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    _service.dispose();
    super.dispose();
  }

  void _pop() {
    Navigator.pop(
      context,
      TaskDetailsResult(
        delivered: _delivered,
        // Note is consumed at submit time (posted as a private comment to
        // the admins) — never carry it on back-navigation.
        status: _mySubmission?.status,
      ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------------
  // Member: my submission
  // ---------------------------------------------------------------------------

  Future<void> _loadMySubmission() async {
    setState(() => _loadingSubmission = true);
    try {
      final mine = await _service.getMySubmission(_task.id);
      // Also fetch the note the member wrote at submission time
      // (private comment to the admins) — best effort.
      String? note;
      try {
        note = await _service.getMyPostedNote(_task.id);
      } catch (_) {
        note = null;
      }
      if (!mounted) return;
      setState(() {
        _mySubmission = mine;
        _postedNote = note;
        _loadingSubmission = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingSubmission = false);
    }
  }

  Future<void> _pickFiles() async {
    if (_submitting) return;

    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: true,
    );
    if (result == null || !mounted) return;

    const maxBytes = 50 * 1024 * 1024;
    final added = <_PendingUpload>[];
    String? error;

    for (final file in result.files) {
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        error = 'Could not read ${file.name}.';
        continue;
      }
      if (bytes.length > maxBytes) {
        error = '${file.name} is larger than 50MB.';
        continue;
      }
      added.add(
        _PendingUpload(
          name: file.name,
          mime: WorkspaceService.mimeFor(file.name, file.extension),
          bytes: bytes,
        ),
      );
    }

    if (!mounted) return;
    if (added.isNotEmpty) {
      setState(() => _pending.addAll(added));
    }
    if (error != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
  }

  /// Deadline still open? Updating an EXISTING submission (adding/removing
  /// attachments) is only allowed while the deadline has not passed.
  bool get _deadlinePassed =>
      _task.deadline != null && _task.deadline!.isBefore(DateTime.now());

  /// Editing on THIS page ends with the first submission: once a submission
  /// exists the details screen shows it read-only. Updating attachments
  /// after submitting (while the deadline is open and not graded) happens
  /// on the dedicated Edit-Submission screen (member ⋮ menu).
  bool get _submissionLocked => _mySubmission != null;

  Future<void> _submitTask() async {
    if (_submitting) return;

    // This page only ever sends the FIRST submission. Afterwards it is
    // read-only — updates go through the Edit-Submission screen.
    if (_mySubmission != null) return;

    // First submission requires at least one file.
    if (_pending.isEmpty) {
      _showMessage('Add at least one file before submitting.');
      return;
    }
    if (_submissionLocked) return;

    setState(() => _submitting = true);

    // The note is NOT part of the submission payload — it is posted right
    // after a successful submit as a PRIVATE comment to the task admins
    // (POST /api/v1/tasks/{id}/comments with is_private=true). It is sent
    // only once: the first (and only) submission from this page.
    final note = _noteController.text.trim();

    try {
      // 1) Upload every picked file through the presigned flow
      //    (same as the user photo: get upload URL → PUT bytes → asset id).
      final uploaded = <SubmissionAttachment>[];
      for (final file in _pending) {
        final up = await _service.uploadWorkspaceAsset(
          workspaceId: widget.workspace.id,
          fileName: file.name,
          mimeType: file.mime,
          bytes: file.bytes,
        );
        uploaded.add(
          SubmissionAttachment(
            assetId: up.assetId,
            fileType: up.fileType,
            fileName: up.fileName,
            fileSize: up.sizeBytes,
          ),
        );
      }

      // 2) POST the submission with the freshly uploaded attachments
      //    (first submission only — no PUT on this page).
      final TaskSubmission result = await _service.submitTask(
        taskId: _task.id,
        attachments: uploaded,
      );

      if (!mounted) return;

      // -------------------------------------------------------------------
      // Deliver the note: private comment to the task admins. Best effort —
      // a note failure never fails the submission itself; it just appends
      // a warning to the success message.
      // -------------------------------------------------------------------
      var noteDelivered = false;
      if (note.isNotEmpty) {
        try {
          await _service.addTaskComment(
            taskId: _task.id,
            content: note,
            isPrivate: true,
          );
          noteDelivered = true;
        } catch (_) {
          // Non-fatal — handled in the message below.
        }
      }
      if (!mounted) return;

      setState(() {
        _mySubmission = result;
        _pending.clear();
        _submitting = false;
        _noteController.clear();
        // Show the note the member just wrote (read-only card) right away:
        // the screen is now locked and the note was just delivered as a
        // private comment to the admins.
        if (note.isNotEmpty) _postedNote = note;
      });

      final String statusMessage;
      if (result.isGraded) {
        statusMessage = 'Submitted — graded ${_formatGrade(result.grade)}.';
      } else if (result.isReturned) {
        statusMessage = 'Submission returned by your instructor. Update it.';
      } else if (result.isDraft) {
        statusMessage = 'Draft saved.';
      } else {
        statusMessage = 'Submission sent.';
      }
      final String message = note.isEmpty
          ? statusMessage
          : (noteDelivered
              ? '$statusMessage Your note was delivered to the instructor.'
              : '$statusMessage Your note could not be posted.');
      _showMessage(message);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showMessage('Could not submit the task.');
    }
  }

  // ---------------------------------------------------------------------------
  // Files (open / download)
  // ---------------------------------------------------------------------------

  Future<void> _openAsset(String assetId) async {
    if (assetId.trim().isEmpty) {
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
      final uri = Uri.tryParse(info.url);
      if (uri == null) {
        _showMessage('Invalid download link.');
        return;
      }
      // The gateway presigns with a Docker-internal host (minio-service)
      // that the emulator's browser cannot reach. Fetch the bytes in-app
      // (Host header kept intact → signature valid) and open locally.
      if (uri.host == 'minio-service' || uri.host == 'minio') {
        await _downloadAndOpen(info);
        return;
      }
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        _showMessage('Could not open the file.');
      }
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not open the file.');
    }
  }

  /// Downloads the presigned URL in-app and opens the local copy with the
  /// system viewer. Same transport as the upload (host-preserving), so it
  /// works for minio-service URLs with no backend change.
  Future<void> _downloadAndOpen(WorkspaceAssetDownload info) async {
    try {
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
      default:
        return '';
    }
  }

  // ---------------------------------------------------------------------------
  // Staff: deliver
  // ---------------------------------------------------------------------------

  Future<void> _deliverTask() async {
    if (!_isStaff || _delivering) return;
    if (_delivered) {
      _showMessage('This task is already delivered.');
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deliver Task'),
        content: const Text(
          'Deliver this task to all members? They will be able to submit their work.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Deliver',
              style: TextStyle(
                color: Color(0xFF7D0418),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;

    setState(() => _delivering = true);

    try {
      await _service.publishTask(_task.id);
      if (!mounted) return;
      setState(() {
        _delivered = true;
        _delivering = false;
      });
      _pop();
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _delivering = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _delivering = false);
      _showMessage('Could not deliver the task.');
    }
  }

  String _dueText() {
    final d = _task.deadline?.toLocal();
    if (d == null) return 'No due date';
    final today = DateTime.now();
    final sameDay =
        d.year == today.year && d.month == today.month && d.day == today.day;
    final hour12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final minute = d.minute.toString().padLeft(2, '0');
    final period = d.hour >= 12 ? 'PM' : 'AM';
    if (sameDay) return 'Due Today, $hour12:$minute $period';
    return '${_months[d.month - 1]} ${d.day}, ${d.year} • $hour12:$minute $period';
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
          onPressed: _pop,
        ),
        title: Stack(
          alignment: Alignment.center,
          children: [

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
        actions: const [],
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          _header(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _detailsCard(),
                const SizedBox(height: 20),
                _attachmentsSection(),
                if (!_isStaff) ...[
                  const SizedBox(height: 20),
                  _myWorkSection(),
                ],
                const SizedBox(height: 24),
                // The note can only be written BEFORE the first submission.
                // After submitting it is shown read-only (the note becomes
                // a private comment to the admins at submit time).
                if (!_isStaff && _mySubmission == null) _noteInput(),
                if (!_isStaff &&
                    _mySubmission != null &&
                    _postedNote != null &&
                    _postedNote!.trim().isNotEmpty)
                  _postedNoteCard(),
                if (!_isStaff) const SizedBox(height: 16),
                _primaryAction(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Color(0x141D262E),
            blurRadius: 14,
            offset: Offset(0, 4),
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
                text: _delivered ? 'Delivered' : 'Draft',
                background: _delivered
                    ? const Color(0xFFE9E8EB)
                    : const Color(0xFFE3E2E5),
                foreground: const Color(0xFF556066),
              ),
              _metaBadge(
                text: _dueText(),
                icon: Icons.schedule_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
              _metaBadge(
                text: _task.points > 0
                    ? '${_task.points} Points'
                    : '0 Points',
                icon: Icons.star_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
              _metaBadge(
                text: _task.visibility.toUpperCase() == 'PRIVATE'
                    ? 'Private'
                    : 'Public',
                icon: _task.visibility.toUpperCase() == 'PRIVATE'
                    ? Icons.lock_outline_rounded
                    : Icons.public_rounded,
                background: const Color(0xFFE3E2E5),
                foreground: const Color(0xFF343D46),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            _task.title,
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

  Widget _detailsCard() {
    final description = _task.description.trim().isEmpty
        ? 'No description provided for this task.'
        : _task.description;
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

  // ---------------------------------------------------------------------------
  // Task attachments (downloadable — same URL flow as the user photo)
  // ---------------------------------------------------------------------------

  Widget _attachmentsSection() {
    final materials = _task.materials;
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
        if (materials.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 22),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F3F6),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Text(
              'No attachments',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
            ),
          )
        else
          ...materials.map(
            (m) => _fileTile(
              name: m.fileName.isEmpty ? 'File' : m.fileName,
              subtitle: _sizeLabel(m.sizeBytes),
              onTap: m.assetId.isEmpty ? null : () => _openAsset(m.assetId),
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Member: My Work (submission status + files + upload)
  // ---------------------------------------------------------------------------

  Widget _myWorkSection() {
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
        if (_loadingSubmission)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF7D0418),
              ),
            ),
          )
        else
          _submissionCard(),
      ],
    );
  }

  Widget _submissionCard() {
    final submission = _mySubmission;
    final status = submission?.status.toUpperCase() ?? '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Status chip
          Row(
            children: [
              _statusChip(status),
              if (submission?.submittedAt != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _formatClock(submission!.submittedAt!),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF838786),
                    ),
                  ),
                ),
              ],
            ],
          ),

          // Files can still be added/removed while the deadline is open and
          // the submission is not graded — but only from the dedicated
          // Edit Submission page (⋮ menu on the task list), never here.
          if (submission != null &&
              !submission.isGraded &&
              !_deadlinePassed) ...[
            const SizedBox(height: 8),
            const Text(
              'To update your files, use "Edit Submission" from the '
              'task menu (⋮).',
              style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
            ),
          ],

          // Grade + feedback
          if (submission != null && submission.isGraded) ...[
            const SizedBox(height: 12),
            _gradeCard(submission),
          ],

          // Submission attachments (downloadable)
          if (submission != null && submission.attachments.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final a in submission.attachments)
              _fileTile(
                name: a.fileName.isEmpty ? 'File' : a.fileName,
                subtitle: _sizeLabel(a.fileSize),
                onTap: a.assetId.isEmpty ? null : () => _openAsset(a.assetId),
              ),
          ],

          // Deadline notice — the member may only update the submission
          // while the deadline is still open.
          if (_mySubmission != null && _deadlinePassed) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFE7CC),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.lock_clock_outlined,
                    size: 15,
                    color: Color(0xFFB45309),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'The deadline has passed — this submission can no '
                      'longer be updated.',
                      style: TextStyle(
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

          // Upload box — hidden when the submission is locked
          if (!_submissionLocked) ...[
            const SizedBox(height: 14),
            _uploadBox(),
            if (_pending.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final p in _pending)
                _fileTile(
                  name: p.name,
                  subtitle: 'New • ${_sizeLabel(p.size)}',
                  onTap: null,
                  onRemove: _submitting
                      ? null
                      : () => setState(() => _pending.remove(p)),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _statusChip(String status) {
    final (String text, Color fg, Color bg) = switch (status) {
      'GRADED' => ('Graded', const Color(0xFF2E7D32), const Color(0xFFDCEDC8)),
      'SUBMITTED' => (
          'Submitted',
          const Color(0xFF556066),
          const Color(0xFFE3E2E5)
        ),
      'RETURNED' => ('Returned', const Color(0xFFB45309), const Color(0xFFFFE7CC)),
      'DRAFT' => ('Draft', const Color(0xFF556066), const Color(0xFFE3E2E5)),
      _ => ('Not submitted', const Color(0xFF838786), const Color(0xFFEEEDEF)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  Widget _gradeCard(TaskSubmission submission) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFDCEDC8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Grade: ${_formatGrade(submission.grade)}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF2E7D32),
            ),
          ),
          if (submission.feedback.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              submission.feedback.trim(),
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }

  Widget _uploadBox() {
    return InkWell(
      onTap: _submitting ? null : _pickFiles,
      borderRadius: BorderRadius.circular(12),
      child: CustomPaint(
        painter: _DashedRRectPainter(
          color: const Color(0xFFC9CDD1),
          radius: 12,
        ),
        child: const SizedBox(
          width: double.infinity,
          height: 92,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.file_upload_outlined,
                size: 22,
                color: Color(0xFF9AA0A6),
              ),
              SizedBox(height: 6),
              Text(
                'Upload files',
                style: TextStyle(
                  fontSize: 13,
                  color: Color(0xFF9AA0A6),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fileTile({
    required String name,
    required String subtitle,
    VoidCallback? onTap,
    VoidCallback? onRemove,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E4E8)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.insert_drive_file_outlined,
            size: 18,
            color: Color(0xFF7D0418),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1C1E),
                  ),
                ),
                Text(
                  subtitle.isEmpty ? (onTap != null ? 'Tap to open' : '') : subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF838786),
                  ),
                ),
              ],
            ),
          ),
          if (onRemove != null)
            IconButton(
              onPressed: onRemove,
              tooltip: 'Remove',
              icon: const Icon(Icons.close, size: 18, color: Color(0xFF556066)),
            )
          else if (onTap != null)
            IconButton(
              onPressed: onTap,
              tooltip: 'Open',
              icon: const Icon(
                Icons.download_outlined,
                size: 18,
                color: Color(0xFF7D0418),
              ),
            ),
        ],
      ),
    );
  }

  Widget _noteInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Note (optional)',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: Color(0xFF1A1C1E),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _noteController,
          enabled: !_submitting,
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
        const SizedBox(height: 4),
        const Text(
          'Posted as a private comment to the task admins when you submit.',
          style: TextStyle(fontSize: 11, color: Color(0xFF838786)),
        ),
      ],
    );
  }

  /// The note the member wrote at submission time — read-only, because a
  /// note can only be sent with the first submission (private comment).
  Widget _postedNoteCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Your note to the instructor',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: Color(0xFF1A1C1E),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF4F3F6),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            _postedNote!,
            style: const TextStyle(
              fontSize: 14,
              height: 1.4,
              color: Color(0xFF1D262E),
            ),
          ),
        ),
      ],
    );
  }

  Widget _primaryAction() {
    if (_isStaff) {
      return SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton(
          onPressed: _delivered || _delivering ? null : _deliverTask,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF7D0418),
            disabledBackgroundColor: const Color(0xFFE3C4C7),
            foregroundColor: Colors.white,
            elevation: 0,
            shape: const StadiumBorder(),
          ),
          child: _delivering
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  _delivered ? 'Delivered' : 'Deliver Task',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      );
    }

    // Member — once submitted this page is read-only, so the button is
    // just a status label. (Updating the attachments while the deadline is
    // open happens on the dedicated Edit-Submission screen, member ⋮ menu.)
    final submission = _mySubmission;
    final String label;
    if (submission == null) {
      label = 'Submit Task';
    } else if (submission.isGraded) {
      label = 'Submitted — Graded';
    } else if (_deadlinePassed) {
      label = 'Deadline Passed';
    } else {
      // SUBMITTED / RETURNED / DRAFT, deadline open — still read-only here.
      label = 'Submitted';
    }

    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed:
            _submitting || _submissionLocked ? null : _submitTask,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF7D0418),
          disabledBackgroundColor: const Color(0xFFE3C4C7),
          foregroundColor: Colors.white,
          elevation: 0,
          shape: const StadiumBorder(),
        ),
        child: _submitting
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Text(
                label,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedRRectPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    const dash = 6.0;
    const gap = 4.0;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = distance + dash;
        canvas.drawPath(
          metric.extractPath(distance, next.clamp(0, metric.length)),
          paint,
        );
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

String _formatGrade(double grade) =>
    grade == grade.roundToDouble() ? grade.toInt().toString() : grade.toString();

String _sizeLabel(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _formatClock(DateTime date) {
  final local = date.toLocal();
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'PM' : 'AM';
  return '${_months[local.month - 1]} ${local.day} • $hour12:$minute $period';
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
