import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'submission_management_screen.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';
import '../utils/text_direction.dart';

/// Result returned when a task's details page pops.
///
/// - [delivered]: true when a staff user delivered the task.
/// - [status]: the member's submission status after submit/update
///   (SUBMITTED / GRADED / RETURNED / DRAFT), so the Tasks list can
///   refresh the card badge on pop.
class TaskDetailsResult {
  final bool delivered;
  final String? status;
  final DateTime? deadline;

  const TaskDetailsResult({this.delivered = false, this.status, this.deadline});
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
///   • POST /api/v1/workspaces/{id}/assets/upload → every attachment
///   • GET  /api/v1/workspaces/{id}/assets/{id} → open/download any file
///                                                (task materials AND the
///                                                member's own submission files)
///
/// STAFF (ADMIN / MODERATOR):
///   • POST /api/v1/tasks/{id}  → deliver / publish
///   • GET download URL for every task material
///
/// A member can never submit once the deadline has passed — enforced in
/// logic in `_submitTask` (and the button is also disabled past deadline).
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
        // PRESERVE THE DEADLINE: if a server response ever omits it, keep
        // the deadline we already have so it never disappears from the UI
        // (e.g. after delivering a task).
        final preservedDeadline = fresh.deadline ??
            _task.deadline ??
            WorkspaceTask.getCachedDeadline(widget.task.id);
        if (preservedDeadline != null) {
          WorkspaceTask.cacheDeadline(widget.task.id, preservedDeadline);
        }
        _task = fresh.copyWith(
          deadline: preservedDeadline,
        );
        _delivered = fresh.isDelivered;
      });
    } catch (_) {
      // Keep the task passed in by the list — worst case it is slightly
      // stale (materials may come from the list response).
    }
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  void _pop() {
    Navigator.pop(
      context,
      TaskDetailsResult(
        delivered: _delivered,
        status: _mySubmission?.status,
        deadline: _task.deadline,
      ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showNexusSnack(context, message);
  }

  // ---------------------------------------------------------------------------
  // Member: my submission
  // ---------------------------------------------------------------------------

  Future<void> _loadMySubmission() async {
    setState(() => _loadingSubmission = true);
    try {
      final mine = await _service.getMySubmission(_task.id);
      if (!mounted) return;
      setState(() {
        _mySubmission = mine;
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
      _task.deadline != null &&
      _task.deadline!.toLocal().isBefore(DateTime.now());

  /// Editing on THIS page ends with the first submission: once a submission
  /// exists the details screen shows it read-only. Updating attachments
  /// after submitting (while the deadline is open and not graded) happens
  /// on the dedicated Edit-Submission screen (member ⋮ menu).
  bool get _submissionLocked => _mySubmission != null;

  Future<void> _submitTask() async {
    if (_submitting) return;

    // LOGIC-LEVEL guard: a member can never submit once the deadline has
    // passed, even if the button still looks enabled (stale UI / race).
    if (_deadlinePassed) {
      _showMessage(context.l10n.theDeadlineHasPassedYouCan2);
      return;
    }

    // This page only ever sends the FIRST submission. Afterwards it is
    // read-only — updates go through the Edit-Submission screen.
    if (_mySubmission != null) return;

    // First submission requires at least one file.
    if (_pending.isEmpty) {
      _showMessage(context.l10n.addAtLeastOneFileBefore);
      return;
    }
    if (_submissionLocked) return;

    setState(() => _submitting = true);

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

      setState(() {
        _mySubmission = result;
        _pending.clear();
        _submitting = false;
      });

      final String statusMessage;
      if (result.isGraded) {
        statusMessage = context.l10n.submittedAndReviewed(_formatGrade(result.grade));
      } else if (result.isReturned) {
        statusMessage = context.l10n.submissionReturnedByYourInstructorUpdate;
      } else if (result.isDraft) {
        statusMessage = context.l10n.draftSaved;
      } else {
        statusMessage = context.l10n.submissionSent;
      }
      _showMessage(statusMessage);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showMessage(context.l10n.couldNotSubmitTheTask);
    }
  }

  // ---------------------------------------------------------------------------
  // Files (open / download) — always fetch bytes in-app so minio-service
  // and localhost URLs work on the emulator (Host header kept).
  // ---------------------------------------------------------------------------

  Future<void> _openAsset(String assetId) async {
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

  /// Downloads the presigned URL in-app and opens the local copy with the
  /// system viewer. Same transport as the upload (host-preserving), so it
  /// works for minio-service / localhost URLs with no backend change.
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

  // ---------------------------------------------------------------------------
  // Staff: deliver
  // ---------------------------------------------------------------------------

  Future<void> _deliverTask() async {
    if (!_isStaff || _delivering) return;
    if (_delivered) {
      _showMessage(context.l10n.thisTaskIsAlreadyDelivered);
      return;
    }

    final ok = await showNexusConfirmDialog(
      context,
      title: context.l10n.deliverTask,
      message:
          context.l10n.deliverThisTaskToAllMembers,
      confirmLabel: context.l10n.deliver,
      icon: Icons.send_rounded,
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
      _showMessage(context.l10n.couldNotDeliverTheTask);
    }
  }

  String _dueText() {
    final d = _task.deadline?.toLocal();
    if (d == null) return context.l10n.noDueDate;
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

  bool get _isPrivate => _task.visibility.toUpperCase() == 'PRIVATE';

  /// "4h 12m left" / "2d 3h left" / "Deadline passed".
  String _leftText() {
    final d = _task.deadline?.toLocal();
    if (d == null) return context.l10n.noDeadline;
    final diff = d.difference(DateTime.now());
    if (diff.isNegative) return context.l10n.deadlinePassed;
    if (diff.inDays >= 1) return '${diff.inDays}d ${diff.inHours % 24}h left';
    if (diff.inHours >= 1) return '${diff.inHours}h ${diff.inMinutes % 60}m left';
    return '${diff.inMinutes}m left';
  }

  /// Share of the delivery → deadline window already used (null = unknown).
  double? _timeUsed() {
    final d = _task.deadline?.toLocal();
    final start = _task.deliveredAt?.toLocal();
    if (d == null || start == null || !d.isAfter(start)) return null;
    final total = d.difference(start).inSeconds;
    final used = DateTime.now().difference(start).inSeconds;
    return (used / total).clamp(0.0, 1.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _pop();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: NexusBackdrop(
          child: SafeArea(
            bottom: false,
            child: Builder(builder: (context) {
              final p = NexusScope.of(context);
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                children: [
                  RiseIn(
                    offsetY: 8,
                    child: NexusTopRow(title: context.l10n.taskDetails, onBack: _pop),
                  ),
                  const SizedBox(height: 18),
                  RiseIn(
                    delay: const Duration(milliseconds: 60),
                    child: _isStaff ? _staffHeader(p) : _memberHero(p),
                  ),
                  if (!_isStaff) ...[
                    const SizedBox(height: 14),
                    RiseIn(
                      delay: const Duration(milliseconds: 120),
                      child: _descriptionCard(p),
                    ),
                  ],
                  const SizedBox(height: 18),
                  RiseIn(
                    delay: const Duration(milliseconds: 180),
                    child: _attachmentsSection(p),
                  ),
                  const SizedBox(height: 18),
                  RiseIn(
                    delay: const Duration(milliseconds: 240),
                    child: _isStaff ? _deliverHero(p) : _myWorkCard(p),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  // ---- member hero ----------------------------------------------------------

  Widget _memberHero(NexusPalette p) {
    final used = _timeUsed();
    return NexusHeroCard(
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
                      label: _delivered ? context.l10n.stagePublished : context.l10n.stageDraft,
                      tone: NexusTone.hero,
                    ),
                    NexusToneChip(
                      label: _isPrivate ? context.l10n.visibilityPrivate : context.l10n.visibilityPublic,
                      tone: NexusTone.hero,
                      icon: _isPrivate
                          ? Icons.lock_outline_rounded
                          : Icons.public_rounded,
                    ),
                  ],
                ),
              ),
              NexusPointsChip(points: _task.points, onHero: true),
            ],
          ),
          const SizedBox(height: 12),
          ContentText(
            _task.title,
            style: AppTypography.asSerif(TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -.48,
              height: 1.2,
              color: Colors.white,
            )),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(Icons.schedule_rounded, size: 20, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _dueText(),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        _leftText(),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: nexusOnHero,
                        ),
                      ),
                    ],
                  ),
                ),
                if (used != null) ...[
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 60,
                    child: NexusBar(value: used, onHero: true),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- staff header ---------------------------------------------------------

  Widget _staffHeader(NexusPalette p) {
    final description = _task.description.trim();
    return GlassSurface(
      radius: 28,
      padding: const EdgeInsets.all(20),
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
                      label: _delivered ? context.l10n.stagePublished : context.l10n.stageDraft,
                      tone: _delivered ? NexusTone.mint : NexusTone.amber,
                    ),
                    NexusToneChip(
                      label: _isPrivate ? context.l10n.visibilityPrivate : context.l10n.visibilityPublic,
                      tone: NexusTone.neutral,
                      icon: _isPrivate
                          ? Icons.lock_outline_rounded
                          : Icons.public_rounded,
                    ),
                  ],
                ),
              ),
              NexusPointsChip(points: _task.points),
            ],
          ),
          const SizedBox(height: 12),
          ContentText(
            _task.title,
            style: AppTypography.asSerif(TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -.48,
              height: 1.2,
              color: p.ink,
            )),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.calendar_today_outlined, size: 16, color: p.ink3),
              const SizedBox(width: 8),
              Flexible(child: Text(_dueText(), style: NexusText.small(p))),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            description.isEmpty
                ? context.l10n.noDescriptionProvidedForThisTask
                : description,
            style: NexusText.body(p),
          ),
        ],
      ),
    );
  }

  Widget _deliverHero(NexusPalette p) {
    return NexusHeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _delivered ? context.l10n.thisTaskIsAlreadyDelivered : context.l10n.readyToShare,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _delivered
                ? context.l10n.membersCanSeeItAndSubmit
                : context.l10n.membersCanTSeeThisTask,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: nexusOnHero,
            ),
          ),
          const SizedBox(height: 14),
          _delivered
              ? NexusWhiteButton(
                  label: context.l10n.viewSubmissions,
                  icon: Icons.inbox_outlined,
                  onPressed: () => Navigator.push<void>(
                    context,
                    nexusPushRoute(
                      (context) => SubmissionManagementScreen(
                        workspace: widget.workspace,
                        task: _task,
                      ),
                    ),
                  ),
                )
              : NexusWhiteButton(
                  label: context.l10n.deliverTask,
                  icon: Icons.send_rounded,
                  loading: _delivering,
                  onPressed: _delivering ? null : _deliverTask,
                ),
        ],
      ),
    );
  }

  // ---- shared ---------------------------------------------------------------

  Widget _descriptionCard(NexusPalette p) {
    final description = _task.description.trim();
    return GlassSurface(
      radius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NexusOverLabel(context.l10n.description),
          const SizedBox(height: 8),
          Text(
            description.isEmpty
                ? context.l10n.noDescriptionProvidedForThisTask
                : description,
            style: NexusText.body(p),
          ),
        ],
      ),
    );
  }

  Widget _attachmentsSection(NexusPalette p) {
    final materials = _task.materials;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.l10n.attachments,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: p.ink,
          ),
        ),
        const SizedBox(height: 10),
        if (materials.isEmpty)
          GlassSurface(
            radius: 18,
            padding: const EdgeInsets.all(14),
            child: Text(context.l10n.noAttachments, style: NexusText.small(p)),
          )
        else
          for (var i = 0; i < materials.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _materialTile(materials[i]),
          ],
      ],
    );
  }

  Widget _materialTile(WorkspaceTaskMaterial m) {
    final size = _sizeLabel(m.sizeBytes);
    final canOpen = m.assetId.isNotEmpty;
    return NexusFileTile(
      name: m.fileName.isEmpty ? context.l10n.file : m.fileName,
      caption: [
        if (size.isNotEmpty) size,
        if (canOpen) context.l10n.tapToOpen,
      ].join(' · '),
      onTap: canOpen ? () => _openAsset(m.assetId) : null,
      trailing: canOpen
          ? NexusSmallIconButton(
              icon: Icons.download_rounded,
              tooltip: 'Download ${m.fileName}',
              onPressed: () => _openAsset(m.assetId),
            )
          : null,
    );
  }

  // ---- member: my work --------------------------------------------------------

  ({String label, NexusTone tone}) _statusChip(String status) {
    return switch (status) {
      'GRADED' => (label: context.l10n.subStatGraded, tone: NexusTone.mint),
      'SUBMITTED' => (label: context.l10n.subStatSubmitted, tone: NexusTone.blue),
      'RETURNED' => (label: context.l10n.stageReturned, tone: NexusTone.amber),
      'DRAFT' => (label: context.l10n.statDraft, tone: NexusTone.neutral),
      _ => (label: context.l10n.subTabNotSubmitted, tone: NexusTone.amber),
    };
  }

  Widget _myWorkCard(NexusPalette p) {
    final submission = _mySubmission;
    final status = submission?.status.toUpperCase() ?? '';
    final chip = _statusChip(status);

    return GlassSurface(
      radius: 28,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.myWork,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                  ),
                ),
              ),
              if (!_loadingSubmission)
                NexusToneChip(label: chip.label, tone: chip.tone),
            ],
          ),
          const SizedBox(height: 14),
          if (_loadingSubmission)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: NexusLoader(size: 24),
            )
          else if (submission == null)
            ..._openWork(p)
          else
            ..._sentWork(p, submission),
        ],
      ),
    );
  }

  /// Before the first submission: upload + Submit task.
  List<Widget> _openWork(NexusPalette p) {
    final passed = _deadlinePassed;
    return [
      if (!passed)
        NexusUploadBox(
          title: context.l10n.uploadFiles,
          caption: context.l10n.upTo50mbEach,
          centered: true,
          onTap: _submitting ? null : _pickFiles,
        ),
      for (final f in _pending) ...[
        const SizedBox(height: 10),
        RiseIn(
          offsetY: 8,
          child: NexusFileTile(
            name: f.name,
            caption: 'New • ${_sizeLabel(f.size)}',
            trailing: NexusSmallIconButton(
              icon: Icons.close_rounded,
              tooltip: context.l10n.removeFile,
              danger: true,
              onPressed:
                  _submitting ? null : () => setState(() => _pending.remove(f)),
            ),
          ),
        ),
      ],
      if (passed)
        NexusInfoBanner(
          title: context.l10n.deadlinePassed,
          text: context.l10n.theDeadlineHasPassedYouCan2,
          tone: NexusTone.danger,
          icon: Icons.lock_clock_outlined,
        ),
      const SizedBox(height: 14),
      NexusButton(
        label: passed ? context.l10n.deadlinePassed : context.l10n.submitTask,
        leadingIcon: passed ? Icons.lock_clock_outlined : Icons.send_rounded,
        loading: _submitting,
        onPressed: _submitting || _submissionLocked || passed ? null : _submitTask,
      ),
    ];
  }

  /// After submitting: read-only state on this page.
  List<Widget> _sentWork(NexusPalette p, TaskSubmission submission) {
    final strip = submission.isGraded
        ? (text: context.l10n.reviewedWithScore('${_formatGrade(submission.grade)} / ${_task.points}'), tone: NexusTone.mint, icon: Icons.verified_outlined)
        : submission.isReturned
            ? (text: context.l10n.returnedByYourInstructor, tone: NexusTone.amber, icon: Icons.undo_rounded)
            : submission.isDraft
                ? (text: context.l10n.draftSaved, tone: NexusTone.neutral, icon: Icons.edit_note_rounded)
                : (text: context.l10n.submissionSent, tone: NexusTone.mint, icon: Icons.check_circle_outline_rounded);
    return [
      NexusStatusStrip(text: strip.text, tone: strip.tone, icon: strip.icon),
      if (submission.submittedAt != null) ...[
        const SizedBox(height: 8),
        Text(
          'Submitted ${_formatClock(submission.submittedAt!)}',
          style: NexusText.cap(p),
        ),
      ],
      if (submission.isGraded && submission.feedback.trim().isNotEmpty) ...[
        const SizedBox(height: 12),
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
      for (final a in submission.attachments) ...[
        const SizedBox(height: 10),
        NexusFileTile(
          name: a.fileName.isEmpty ? context.l10n.file : a.fileName,
          caption: [
            if (_sizeLabel(a.fileSize).isNotEmpty) _sizeLabel(a.fileSize),
            if (a.assetId.isNotEmpty) context.l10n.tapToOpen,
          ].join(' · '),
          onTap: a.assetId.isEmpty ? null : () => _openAsset(a.assetId),
          trailing: a.assetId.isEmpty
              ? null
              : NexusSmallIconButton(
                  icon: Icons.download_rounded,
                  tooltip: 'Download ${a.fileName}',
                  onPressed: () => _openAsset(a.assetId),
                ),
        ),
      ],
      if (!submission.isGraded && !_deadlinePassed) ...[
        const SizedBox(height: 12),
        Text(
          context.l10n.toUpdateYourFilesUseEdit,
          style: NexusText.small(p),
        ),
      ],
      if (_deadlinePassed) ...[
        const SizedBox(height: 12),
        NexusInfoBanner(
          title: context.l10n.lockedDeadlinePassed,
          text: context.l10n.theDeadlineHasPassedThisSubmission2,
          tone: NexusTone.amber,
          icon: Icons.lock_clock_outlined,
        ),
      ],
    ];
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

String _formatGrade(double grade) =>
    grade == grade.roundToDouble() ? grade.toInt().toString() : grade.toString();

String _sizeLabel(int bytes) => nexusFileSize(bytes);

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
