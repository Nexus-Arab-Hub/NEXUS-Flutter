import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../utils/user_messages.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';
import '../utils/text_direction.dart';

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
      ]);
      if (!mounted) return;
      final task = results[0] as WorkspaceTask;
      final submission = results[1] as TaskSubmission?;
      final preservedDeadline = task.deadline ??
          widget.task.deadline ??
          WorkspaceTask.getCachedDeadline(widget.task.id);
      if (preservedDeadline != null) {
        WorkspaceTask.cacheDeadline(widget.task.id, preservedDeadline);
      }
      setState(() {
        _task = task.copyWith(deadline: preservedDeadline);
        _mySubmission = submission;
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
        _error = userMessageFor(e);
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
    if (status.isEmpty) return context.l10n.subTabNotSubmitted;
    return status.toUpperCase();
  }

  String _deadlineText() => _deadline == null
      ? context.l10n.noDueDate
      : (_pastDeadline
          ? 'Due ${_formatDateTime(_deadline!)} (passed)'
          : 'Due ${_formatDateTime(_deadline!)}');

  String _visibilityText() =>
      _task.visibility.toUpperCase() == 'PRIVATE' ? context.l10n.visibilityPrivate : context.l10n.visibilityPublic;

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
      _showMessage(context.l10n.couldNotUploadTheFile);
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
      _showMessage(context.l10n.couldNotUploadTheFile);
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
      _showMessage(context.l10n.thisFileHasNoAssetId);
      return;
    }
    try {
      final info = await _service.getWorkspaceAssetDownload(
        workspaceId: widget.workspace.id,
        assetId: assetId,
      );
      if (!mounted) return;
      if (info == null || info.url.isEmpty) {
        _showMessage(context.l10n.couldNotResolveTheDownloadLink);
        return;
      }
      await _downloadAndOpen(info);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage(context.l10n.couldNotOpenTheFile);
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
          context.l10n.couldNotOpenAutomatically,
        );
      }
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage(context.l10n.couldNotDownloadTheFile);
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

      final String message;
      if (result.isGraded) {
        message = context.l10n.submittedAndReviewed(_formatGrade(result.grade));
      } else if (result.isReturned) {
        message = context.l10n.submissionReturnedByYourInstructorUpdate;
      } else {
        message = 'Submission updated.';
      }
      _showMessage(message);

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
      _showMessage(context.l10n.couldNotUpdateTheSubmission);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showNexusSnack(context, message);
  }

  // -------------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------------

  void _popWithResult() {
    Navigator.pop(
      context,
      MemberEditSubmissionResult(
        changed: _changed,
        status: _statusText,
      ),
    );
  }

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
              child: Row(
                children: [
                  NexusBackButton(onPressed: _popWithResult),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(context.l10n.editSubmission, style: NexusText.title(p)),
                  ),
                  if (!_loading && _error == null && _canSave)
                    NexusButton(
                      label: context.l10n.saveChanges,
                      compact: true,
                      loading: _saving,
                      onPressed: _saving ? null : _save,
                    ),
                ],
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

            if (_error != null) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Column(
                  children: [
                    top,
                    Expanded(
                      child: Center(
                        child: NexusErrorCard(
                          title: context.l10n.couldNotLoadYourSubmission,
                          message: _error!,
                          onRetry: _load,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              children: [
                top,
                const SizedBox(height: 18),
                RiseIn(
                  delay: const Duration(milliseconds: 60),
                  child: _hero(p),
                ),
                const SizedBox(height: 14),
                RiseIn(
                  delay: const Duration(milliseconds: 120),
                  child: _existingSubmissionCard(p),
                ),
                const SizedBox(height: 18),
                RiseIn(
                  delay: const Duration(milliseconds: 180),
                  child: _attachmentsEditor(p),
                ),
                if (!_canSave) ...[
                  const SizedBox(height: 14),
                  _lockedHint(),
                ],
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _hero(NexusPalette p) {
    final description = _task.description.trim();
    return GlassSurface(
      radius: 26,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    NexusToneChip(
                      label: _task.isDelivered ? context.l10n.stagePublished : context.l10n.stageDraft,
                      tone: _task.isDelivered ? NexusTone.mint : NexusTone.amber,
                    ),
                    NexusToneChip(
                      label: _visibilityText(),
                      tone: NexusTone.neutral,
                    ),
                  ],
                ),
              ),
              NexusPointsChip(points: _task.points),
            ],
          ),
          const SizedBox(height: 10),
          ContentText(
            _task.title,
            style: AppTypography.asSerif(TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -.44,
              height: 1.2,
              color: p.ink,
            )),
          ),
          const SizedBox(height: 10),
          NexusToneChip(
            label: _deadlineText(),
            tone: _pastDeadline ? NexusTone.danger : NexusTone.blue,
            icon: Icons.schedule_rounded,
          ),
          const SizedBox(height: 10),
          Text(
            description.isEmpty
                ? context.l10n.updateYourSubmittedWorkBeforeThe
                : description,
            style: NexusText.small(p),
          ),
        ],
      ),
    );
  }

  NexusToneChip _statusChip() {
    final status = _mySubmission?.status.toUpperCase() ?? '';
    return switch (status) {
      'GRADED' => NexusToneChip(label: context.l10n.subStatGraded, tone: NexusTone.mint),
      'SUBMITTED' => NexusToneChip(label: context.l10n.subStatSubmitted, tone: NexusTone.blue),
      'RETURNED' => NexusToneChip(label: context.l10n.stageReturned, tone: NexusTone.amber),
      'DRAFT' => NexusToneChip(label: context.l10n.statDraft, tone: NexusTone.neutral),
      _ => NexusToneChip(label: context.l10n.subTabNotSubmitted, tone: NexusTone.neutral),
    };
  }

  Widget _existingSubmissionCard(NexusPalette p) {
    final submission = _mySubmission;
    return GlassSurface(
      radius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NexusOverLabel(context.l10n.existingSubmission),
          const SizedBox(height: 12),
          Row(
            children: [
              const NexusPersonAvatar(initials: 'ME', tone: NexusTone.maroon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.l10n.you, style: NexusText.strong(p)),
                    Text(
                      submission?.submittedAt != null
                          ? 'Submitted ${_formatDateTime(submission!.submittedAt!)}'
                          : (_task.deliveredAt != null
                              ? 'Task published ${_formatDateTime(_task.deliveredAt!)}'
                              : context.l10n.stripNotSubmitted),
                      style: NexusText.cap(p),
                    ),
                  ],
                ),
              ),
              _statusChip(),
            ],
          ),
          if (submission != null && submission.isGraded) ...[
            const SizedBox(height: 12),
            NexusStatusStrip(
              text: context.l10n.scoreValue(_formatGrade(submission.grade)),
              tone: NexusTone.mint,
              icon: Icons.verified_outlined,
            ),
            if (submission.feedback.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsetsDirectional.only(start: 12),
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
          ],
        ],
      ),
    );
  }

  Widget _attachmentsEditor(NexusPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.l10n.myWork,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: p.ink,
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < _attachments.length; i++) ...[
          RiseIn(
            key: ValueKey('att-$i-${_attachments[i].data.assetId}'),
            offsetY: 8,
            child: _editableAttachmentTile(p, i),
          ),
          const SizedBox(height: 10),
        ],
        if (_attachments.isEmpty) ...[
          NexusInfoBanner(
            title: context.l10n.addAtLeastOneFile,
            text: context.l10n.youNeedAtLeastOneAttachment,
            tone: NexusTone.danger,
            icon: Icons.error_outline_rounded,
          ),
          const SizedBox(height: 10),
        ],
        if (!_isLocked)
          NexusUploadBox(
            title: context.l10n.addAttachment,
            caption: context.l10n.tapToAddAnotherFileTo,
            loading: _saving,
            onTap: _saving ? null : _pickAndUpload,
          ),
      ],
    );
  }

  Widget _editableAttachmentTile(NexusPalette p, int index) {
    final attachment = _attachments[index];
    final name =
        attachment.data.fileName.isEmpty ? context.l10n.file : attachment.data.fileName;
    final style = nexusFileStyle(name);
    final solid = nexusToneSolid(style.tone, p);
    final size = _sizeLabel(attachment.data.fileSize);
    final meta = attachment.isNew
        ? (size.isEmpty ? context.l10n.newLabel : 'New • $size')
        : (size.isEmpty ? context.l10n.submittedFile : size);

    return GlassSurface(
      radius: 20,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _openAttachment(attachment),
            child: Row(
              children: [
                NexusIconTile(
                  icon: style.icon,
                  background: solid.bg,
                  foreground: solid.fg,
                  size: 40,
                  radius: 12,
                  iconSize: 19,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ContentText(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NexusText.strong(p),
                      ),
                      Text(meta, style: NexusText.cap(p)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              NexusMiniButton(
                label: context.l10n.download,
                icon: Icons.download_rounded,
                tone: NexusTone.blue,
                onPressed: _saving ? null : () => _openAttachment(attachment),
              ),
              NexusMiniButton(
                label: context.l10n.replace,
                icon: Icons.swap_horiz_rounded,
                tone: NexusTone.amber,
                onPressed:
                    _isLocked || _saving ? null : () => _replaceAt(index),
              ),
              NexusMiniButton(
                label: context.l10n.remove,
                icon: Icons.delete_outline_rounded,
                tone: NexusTone.danger,
                onPressed: _isLocked || _saving ? null : () => _removeAt(index),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _lockedHint() {
    if (_isGraded) {
      return NexusInfoBanner(
        title: context.l10n.subStatGraded,
        text: context.l10n.thisSubmissionHasBeenGradedAnd,
        tone: NexusTone.mint,
        icon: Icons.check_circle_outline_rounded,
      );
    }
    if (_pastDeadline) {
      return NexusInfoBanner(
        title: context.l10n.lockedDeadlinePassed,
        text: context.l10n.theDeadlineHasPassedThisSubmission,
        tone: NexusTone.danger,
        icon: Icons.lock_outline_rounded,
      );
    }
    if (_attachments.isEmpty) return const SizedBox.shrink();
    return NexusInfoBanner(
      title: context.l10n.loading,
      text: context.l10n.pleaseWaitWhileYourSubmissionLoads,
      tone: NexusTone.neutral,
      icon: Icons.hourglass_empty_rounded,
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

String _sizeLabel(int bytes) => nexusFileSize(bytes);
