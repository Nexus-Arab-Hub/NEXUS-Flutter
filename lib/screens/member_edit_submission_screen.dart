import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';

/// Result returned to the Tasks list when this page pops, so the parent can
/// keep the task's submission state in sync (mark submitted / refresh status).
class MemberEditSubmissionResult {
  final bool changed;
  final String status;

  const MemberEditSubmissionResult({
    required this.changed,
    required this.status,
  });
}

/// One attachment in the editor: the real API model plus a "New" flag
/// (uploaded during THIS editing session).
class _EditableAttachment {
  final SubmissionAttachment data;
  final bool isNew;

  const _EditableAttachment({required this.data, this.isNew = false});
}

/// Member "Edit Submission" page — the member edits their OWN submission,
/// opened from the task card 3-dot menu after they have submitted.
///
/// API (per the Bruno collection):
///   • GET  /api/v1/tasks/{id}/submissions/me   → my submission (+ status)
///   • GET  /api/v1/tasks/{id}                  → fresh task (deadline, ...)
///   • POST /api/v1/workspaces/{id}/assets/upload → every NEW file
///   • POST /api/v1/tasks/{id}/submissions      → submit (no submission yet)
///   • PUT  /api/v1/submissions/{id}            → update (replaces the set)
///   • GET  /api/v1/workspaces/{id}/assets/{id} → download any attachment
///                                                (existing AND newly added)
///   • getMyPostedNote(taskId)                 → pre-fill the note field
///                                                with the note the member
///                                                wrote at the first
///                                                submission (private comment
///                                                to the admins)
///
/// Note (like the old file): the note field IS available here. It starts
/// pre-filled with the note the member wrote at submit time and is posted
/// as a PRIVATE comment to the task admins on save — but only when it
/// actually changed, so re-saving does not spam duplicate comments.
///
/// Update rule (user requirement): the member may update the attachments
/// after submitting **as long as the deadline is still open and the
/// submission is not graded**. Graded or past-deadline → read-only.
class MemberEditSubmissionScreen extends StatefulWidget {
  final WorkspaceModel workspace;
  final WorkspaceTask task;

  const MemberEditSubmissionScreen({
    super.key,
    required this.workspace,
    required this.task,
  });

  @override
  State<MemberEditSubmissionScreen> createState() =>
      _MemberEditSubmissionScreenState();
}

class _MemberEditSubmissionScreenState
    extends State<MemberEditSubmissionScreen> {
  late final WorkspaceService _service;

  /// Live copy of the task (deadline/points may have changed since the
  /// card was rendered) and the member's real submission.
  late WorkspaceTask _task;
  TaskSubmission? _mySubmission;
  List<_EditableAttachment> _attachments = [];

  /// The note the member wrote when they submitted (private comment to the
  /// admins) — used to pre-fill the note field below.
  String? _postedNote;

  /// Note field (like the old file): starts pre-filled with the note sent
  /// at the first submission; re-posted as a private comment to the admins
  /// on save when it changes.
  final TextEditingController _noteController = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    _task = widget.task;
    _load();
  }

  @override
  void dispose() {
    _noteController.dispose();
    _service.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Load (real data)
  // -------------------------------------------------------------------------

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object?>([
        _service.getTask(widget.task.id),
        _service.getMySubmission(widget.task.id),
        _service.getMyPostedNote(widget.task.id),
      ]);
      if (!mounted) return;
      final task = results[0] as WorkspaceTask;
      final submission = results[1] as TaskSubmission?;
      final note = results[2] as String?;
      // Pre-fill the note field with the note already sent (like the old
      // file, but the value the member already wrote is shown first).
      _noteController.text = note ?? '';
      setState(() {
        _task = task;
        _mySubmission = submission;
        _postedNote = note;
        _attachments = [
          for (final a in submission?.attachments ?? const <SubmissionAttachment>[])
            _EditableAttachment(data: a),
        ];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  // -------------------------------------------------------------------------
  // Derived state (update rule: exists && !graded && before deadline)
  // -------------------------------------------------------------------------

  DateTime? get _deadline => _task.deadline;

  bool get _pastDeadline {
    final d = _deadline;
    if (d == null) return false;
    return DateTime.now().isAfter(d);
  }

  bool get _isGraded => _mySubmission?.isGraded ?? false;

  /// May save: at least one attachment, not graded, deadline still open.
  bool get _canSave =>
      !_loading && _attachments.isNotEmpty && !_isGraded && !_pastDeadline;

  bool get _isLocked => _loading || _isGraded || _pastDeadline;

  String get _statusText {
    final status = _mySubmission?.status.trim() ?? '';
    if (status.isEmpty) return 'Not submitted';
    return status.toUpperCase();
  }

  String _deadlineText() => _deadline == null
      ? 'No due date'
      : (_pastDeadline
          ? 'Due ${_formatDateTime(_deadline!)} (passed)'
          : 'Due ${_formatDateTime(_deadline!)}');

  String _pointsText() => _task.points > 0 ? '${_task.points} Points' : '0 Points';

  String _visibilityText() =>
      _task.visibility.toUpperCase() == 'PRIVATE' ? 'Private' : 'Public';

  // -------------------------------------------------------------------------
  // Attachment actions (REAL uploads via the shared presigned flow)
  // -------------------------------------------------------------------------

  Future<void> _pickAndUpload() async {
    if (_isLocked || _saving) return;

    final result = await FilePicker.platform.pickFiles(
      allowMultiple: false,
      withData: true,
    );
    if (result == null || !mounted) return;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      _showMessage('Could not read ${file.name}.');
      return;
    }
    if (bytes.length > 50 * 1024 * 1024) {
      _showMessage('${file.name} is larger than 50MB.');
      return;
    }

    try {
      final mime = WorkspaceService.mimeFor(file.name, file.extension);
      final uploaded = await _service.uploadWorkspaceAsset(
        workspaceId: widget.workspace.id,
        fileName: file.name,
        mimeType: mime,
        bytes: bytes,
      );
      if (!mounted) return;
      final attachment = SubmissionAttachment(
        assetId: uploaded.assetId,
        fileType: uploaded.fileType.isNotEmpty ? uploaded.fileType : mime,
        fileName: uploaded.fileName.isEmpty ? file.name : uploaded.fileName,
        fileSize: bytes.length,
      );
      setState(() {
        _attachments = [..._attachments, _EditableAttachment(data: attachment, isNew: true)];
        _changed = true;
      });
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not upload the file.');
    }
  }

  /// Replace an existing attachment: upload the new file and swap it in.
  /// The PUT below sends ONLY the current list, so the old asset is
  /// dropped from the submission set (the backend replaces the set).
  Future<void> _replaceAt(int index) async {
    if (_isLocked || _saving) return;

    final result = await FilePicker.platform.pickFiles(
      allowMultiple: false,
      withData: true,
    );
    if (result == null || !mounted) return;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      _showMessage('Could not read ${file.name}.');
      return;
    }
    if (bytes.length > 50 * 1024 * 1024) {
      _showMessage('${file.name} is larger than 50MB.');
      return;
    }

    try {
      final mime = WorkspaceService.mimeFor(file.name, file.extension);
      final uploaded = await _service.uploadWorkspaceAsset(
        workspaceId: widget.workspace.id,
        fileName: file.name,
        mimeType: mime,
        bytes: bytes,
      );
      if (!mounted) return;
      final attachment = SubmissionAttachment(
        assetId: uploaded.assetId,
        fileType: uploaded.fileType.isNotEmpty ? uploaded.fileType : mime,
        fileName: uploaded.fileName.isEmpty ? file.name : uploaded.fileName,
        fileSize: bytes.length,
      );
      setState(() {
        _attachments[index] = _EditableAttachment(data: attachment, isNew: true);
        _changed = true;
      });
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not upload the file.');
    }
  }

  void _removeAt(int index) {
    setState(() {
      _attachments.removeAt(index);
      _changed = true;
    });
  }

  // -------------------------------------------------------------------------
  // Download (same in-app flow as the details screen / user photo)
  // -------------------------------------------------------------------------

  Future<void> _openAttachment(_EditableAttachment attachment) async {
    final assetId = attachment.data.assetId;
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
      await _downloadAndOpen(info);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not open the file.');
    }
  }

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

  // -------------------------------------------------------------------------
  // Save (real PUT / submissions POST)
  // -------------------------------------------------------------------------

  Future<void> _save() async {
    if (!_canSave || _saving) return;
    setState(() => _saving = true);

    // Note (like the old file): posted as a PRIVATE comment to the task
    // admins on save — only when it actually changed, so re-saving does
    // not create duplicate comments in the admin inbox.
    final note = _noteController.text.trim();
    final previousNote = _postedNote?.trim() ?? '';
    final shouldPostNote = note.isNotEmpty && note != previousNote;

    try {
      final attachments =
          _attachments.map((a) => a.data).toList(growable: false);

      final TaskSubmission result;
      if (_mySubmission == null || _mySubmission!.id.isEmpty) {
        result = await _service.submitTask(
          taskId: _task.id,
          attachments: attachments,
        );
      } else {
        result = await _service.updateSubmission(
          submissionId: _mySubmission!.id,
          attachments: attachments,
        );
      }

      if (!mounted) return;

      // Deliver the note — best effort, a note failure never fails the
      // save itself.
      var noteDelivered = false;
      if (shouldPostNote) {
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

      final String message;
      if (result.isGraded) {
        message = 'Submitted — graded ${_formatGrade(result.grade)}.';
      } else if (result.isReturned) {
        message = 'Submission returned by your instructor. Update it.';
      } else {
        message = 'Submission updated.';
      }
      final String fullMessage = shouldPostNote
          ? (noteDelivered
              ? '$message Your note was delivered to the instructor.'
              : '$message Your note could not be posted.')
          : message;
      _showMessage(fullMessage);

      Navigator.pop(
        context,
        MemberEditSubmissionResult(
          changed: true,
          status: result.status.trim().toUpperCase(),
        ),
      );
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('Could not update the submission.');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
          onPressed: () {
            Navigator.pop(
              context,
              MemberEditSubmissionResult(
                changed: _changed,
                status: _statusText,
              ),
            );
          },
        ),
        title: Stack(
          alignment: Alignment.center,
          children: [

            const Text(
              'Edit Submission',
              style: TextStyle(
                color: Color(0xFF1A1C1E),
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF7D0418)),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFF556066)),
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
                )
              : ListView(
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
                          _existingSubmissionCard(),
                          const SizedBox(height: 20),
                          _attachmentsEditor(),
                          const SizedBox(height: 20),
                          _noteSection(),
                          const SizedBox(height: 20),
                          if (_canSave)
                            _primaryButton(
                                label: 'Save Changes', onPressed: _save)
                          else
                            _lockedHint(),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  // -------------------------------------------------------------------------
  // Hero header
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
                text: _task.isDelivered ? 'Delivered' : 'Draft',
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
            _task.title,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1C1E),
              height: 1.15,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Update your submitted work before the deadline.',
            style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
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
  // Description + existing submission info
  // -------------------------------------------------------------------------

  Widget _descriptionCard() {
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

  Widget _existingSubmissionCard() {
    final submission = _mySubmission;
    final existing = _attachments.where((a) => !a.isNew).toList();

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
          const Text(
            'Existing Submission',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1A1C1E),
            ),
          ),
          const SizedBox(height: 12),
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
                      submission?.submittedAt != null
                          ? 'Submitted ${_formatDateTime(submission!.submittedAt!)}'
                          : (_task.deliveredAt != null
                              ? 'Task published ${_formatDateTime(_task.deliveredAt!)}'
                              : 'Not submitted yet'),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF838786),
                      ),
                    ),
                  ],
                ),
              ),
              _statusChip(),
            ],
          ),

          // Grade + feedback when graded
          if (submission != null && submission.isGraded) ...[
            const SizedBox(height: 12),
            Container(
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
            ),
          ],

          if (existing.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Current files',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF556066),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final attach in existing)
                  _attachmentChip(attach),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusChip() {
    final status = _statusText;
    final (String text, Color fg, Color bg) = switch (status) {
      'GRADED' => ('Graded', const Color(0xFF2E7D32), const Color(0xFFDCEDC8)),
      'SUBMITTED' => ('Submitted', const Color(0xFF556066), const Color(0xFFE9E8EB)),
      'RETURNED' => ('Returned', const Color(0xFFB45309), const Color(0xFFFFE7CC)),
      'DRAFT' => ('Draft', const Color(0xFF556066), const Color(0xFFE9E8EB)),
      _ => ('Not submitted', const Color(0xFF838786), const Color(0xFFEEEDEF)),
    };
    final IconData icon = status == 'GRADED'
        ? Icons.check_circle_outline_rounded
        : Icons.schedule_rounded;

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

  Widget _attachmentChip(_EditableAttachment attachment) {
    return GestureDetector(
      onTap: () => _openAttachment(attachment),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F3F6),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.insert_drive_file_outlined,
                size: 15, color: Color(0xFF7D0418)),
            const SizedBox(width: 6),
            // Long file names must never blow the card width: cap the
            // text at 200px and ellipsize (tap still downloads the file).
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Text(
                attachment.data.fileName.isEmpty
                    ? 'File'
                    : attachment.data.fileName,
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
            const Icon(Icons.download_outlined,
                size: 12, color: Color(0xFF7D0418)),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Attachments editor (view / add / replace / remove / download)
  // -------------------------------------------------------------------------

  Widget _attachmentsEditor() {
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
        if (_attachments.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (var i = 0; i < _attachments.length; i++) ...[
            _editableAttachmentTile(i),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  Widget _uploadBox() {
    return InkWell(
      onTap: _isLocked || _saving ? null : _pickAndUpload,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        height: 120,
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
              child: const Icon(Icons.add_rounded, size: 26, color: Colors.white),
            ),
            const SizedBox(height: 12),
            const Text(
              'Add Attachment',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1A1C1E),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Tap to add another file to your submission.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Color(0xFF838786)),
            ),
          ],
        ),
      ),
    );
  }

  /// Editable tile showing one attachment: tap the file row to download,
  /// Replace/Remove on the right.
  Widget _editableAttachmentTile(int index) {
    final attachment = _attachments[index];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => _openAttachment(attachment),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: const Icon(Icons.insert_drive_file_outlined,
                  size: 20, color: Color(0xFF7D0418)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        attachment.data.fileName.isEmpty
                            ? 'File'
                            : attachment.data.fileName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1A1C1E),
                        ),
                      ),
                    ),
                    if (attachment.isNew) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCEFDD),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'New',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF2E7D32),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _sizeLabel(attachment.data.fileSize),
                  style: const TextStyle(fontSize: 12, color: Color(0xFF838786)),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Download',
            onPressed: _saving ? null : () => _openAttachment(attachment),
            icon: const Icon(Icons.download_outlined,
                size: 18, color: Color(0xFF7D0418)),
          ),
          IconButton(
            tooltip: 'Replace',
            onPressed: _isLocked || _saving ? null : () => _replaceAt(index),
            icon: const Icon(Icons.refresh_rounded,
                size: 18, color: Color(0xFF556066)),
          ),
          IconButton(
            tooltip: 'Remove',
            onPressed: _isLocked || _saving ? null : () => _removeAt(index),
            icon: const Icon(Icons.close, size: 18, color: Color(0xFFB42335)),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Note (like the old file — editable, pre-filled with the sent note)
  // -------------------------------------------------------------------------

  Widget _noteSection() {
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
          enabled: !_saving && !_isLocked,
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
          'Posted as a private comment to the task admins when you save.',
          style: TextStyle(fontSize: 11, color: Color(0xFF838786)),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Save / locked
  // -------------------------------------------------------------------------

  Widget _primaryButton({required String label, required VoidCallback onPressed}) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: _saving ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF7D0418),
          disabledBackgroundColor: const Color(0xFFBFA0A5),
          foregroundColor: Colors.white,
          elevation: 0,
          shape: const StadiumBorder(),
        ),
        child: _saving
            ? const SizedBox(
                width: 20,
                height: 20,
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

  Widget _lockedHint() {
    final bool graded = _isGraded;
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
    } else if (_pastDeadline) {
      title = 'Locked — Deadline Passed';
      subtitle = 'The deadline has passed. This submission is now read-only.';
      bg = const Color(0xFFEEEDEF);
      fg = const Color(0xFF556066);
      icon = Icons.lock_outline_rounded;
    } else if (_attachments.isEmpty) {
      title = 'Add at least one file';
      subtitle = 'You need at least one attachment before you can save.';
      bg = const Color(0xFFEEEDEF);
      fg = const Color(0xFF556066);
      icon = Icons.attach_file_rounded;
    } else {
      title = 'Loading…';
      subtitle = 'Please wait while your submission loads.';
      bg = const Color(0xFFEEEDEF);
      fg = const Color(0xFF556066);
      icon = Icons.hourglass_empty_rounded;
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
                  style: TextStyle(fontSize: 12.5, color: fg, height: 1.4),
                ),
              ],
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
