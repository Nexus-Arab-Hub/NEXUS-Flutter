import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'submission_management_screen.dart';
import '../widgets/locked_next_step.dart';
import '../l10n/l10n.dart';
import '../utils/date_formatting.dart';
import '../utils/text_direction.dart';
import '../utils/attachment_picker.dart';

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

    final result = await pickFilesOrMedia(
      context,
      allowMultiple: true,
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

  /// "Due Today · 11:59 PM" / "Due Fri · 5:00 PM", in the app's language
  /// (was English-only "Due Today, 11:59 PM").
  String _dueText() {
    final d = _task.deadline?.toLocal();
    if (d == null) return context.l10n.noDueDate;
    return context.l10n.dueOn(formatRelativeDeadline(d, context.l10n));
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  bool get _isPrivate => _task.visibility.toUpperCase() == 'PRIVATE';

  /// "5 hours left" / "3 days left" / "Deadline passed", localized.
  String _leftText() {
    final d = _task.deadline?.toLocal();
    if (d == null) return context.l10n.noDeadline;
    if (d.isBefore(DateTime.now())) return context.l10n.deadlinePassed;
    return formatTimeLeft(d, context.l10n);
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
    final now = DateTime.now();
    final deadline = _task.deadline?.toLocal();
    final submitted = _mySubmission != null;
    // Same urgency colours as the lists: red once missed, amber within
    // 48 h, neutral otherwise or once handed in.
    final tone = deadline == null || submitted
        ? NexusTone.neutral
        : deadline.isBefore(now)
            ? NexusTone.danger
            : deadline.difference(now) < const Duration(hours: 48)
                ? NexusTone.amber
                : NexusTone.neutral;
    final due = nexusToneColors(tone, p);
    // Round 7: the page leads with the title on a calm card; the one
    // bold element is the Submit button below.
    return GlassSurface(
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
          const SizedBox(height: 14),
          ContentText(_task.title, style: NexusText.headline(p)),
          const SizedBox(height: 14),
          Container(
            key: const ValueKey('task-due-box'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: due.bg,
              borderRadius: BorderRadius.circular(NexusRadius.md),
            ),
            child: Row(
              children: [
                Icon(Icons.schedule_rounded, size: 20, color: due.fg),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _dueText(),
                        style: NexusText.titleS(p).copyWith(color: due.fg),
                      ),
                      Text(
                        _leftText(),
                        style: NexusText.labelM(p).copyWith(color: due.fg),
                      ),
                    ],
                  ),
                ),
                if (used != null) ...[
                  const SizedBox(width: 10),
                  SizedBox(width: 60, child: NexusBar(value: used)),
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
          ContentText(_task.title, style: NexusText.headline(p)),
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
            style: NexusText.titleM(p).copyWith(color: Colors.white),
          ),
          const SizedBox(height: 6),
          Text(
            _delivered
                ? context.l10n.membersCanSeeItAndSubmit
                : context.l10n.membersCanTSeeThisTask,
            style: NexusText.bodyM(p).copyWith(color: p.heroInk2),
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
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NexusOverLabel(context.l10n.description),
          const SizedBox(height: 8),
          ContentText(
            description.isEmpty
                ? context.l10n.noDescriptionProvidedForThisTask
                : description,
            style: NexusText.bodyL(p).copyWith(color: p.ink2),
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
        Semantics(
          header: true,
          child: Text(context.l10n.attachments, style: NexusText.titleM(p)),
        ),
        const SizedBox(height: 10),
        if (materials.isEmpty)
          GlassSurface(
            padding: const EdgeInsets.all(16),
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
              tooltip: context.l10n.downloadNamed(m.fileName),
              onPressed: () => _openAsset(m.assetId),
            )
          : null,
    );
  }

  // ---- member: my work --------------------------------------------------------

  ({String label, NexusTone tone}) _statusChip(String status) {
    return switch (status) {
      'GRADED' => (label: context.l10n.subStatGraded, tone: NexusTone.gold),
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
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(context.l10n.myWork, style: NexusText.titleM(p)),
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
            caption: context.l10n.newFileSize(_sizeLabel(f.size)),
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
        ? (text: context.l10n.reviewedWithScore('${_formatGrade(submission.grade)} / ${_task.points}'), tone: NexusTone.gold, icon: Icons.verified_outlined)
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
          context.l10n.submittedWhen(
            formatActivityTime(submission.submittedAt!, context.l10n),
          ),
          style: NexusText.cap(p),
        ),
      ],
      if (submission.isGraded && submission.feedback.trim().isNotEmpty) ...[
        const SizedBox(height: 12),
        Container(
          // Feedback as a quote: a bar on the start edge (it was drawn on
          // the left in Arabic too), no italics (Arabic has none).
          padding: const EdgeInsetsDirectional.only(start: 12),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(color: p.soft, width: 3),
            ),
          ),
          child: ContentText(
            '“${submission.feedback.trim()}”',
            style: NexusText.bodyM(p).copyWith(color: p.ink),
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
                  tooltip: context.l10n.downloadNamed(a.fileName),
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
        LockedNextStep(
          instructorId: widget.task.createdBy,
          resolveName: (id) async =>
              (await _service.getUserNamesBatch([id]))[id],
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
