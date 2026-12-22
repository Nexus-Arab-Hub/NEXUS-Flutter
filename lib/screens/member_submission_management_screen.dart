import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../utils/date_formatting.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';
import '../utils/text_direction.dart';
import '../utils/attachment_picker.dart';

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

/// The member's own submission for a task (UI wrapper).
/// Backend: `GET /api/v1/tasks/{id}/submissions/me`. Grading fields
/// (grade / feedback / graded_at) are omitted until the task is graded.
class _MemberSubmission {
  final String status; // 'SUBMITTED' | 'GRADED' | 'RETURNED' | 'DRAFT'
  final DateTime submittedAt;
  final DateTime? gradedAt;
  final double? grade;
  final double maxGrade;
  final String? feedback;
  final List<_SubmissionAttachment> attachments;

  const _MemberSubmission({
    required this.status,
    required this.submittedAt,
    this.gradedAt,
    this.grade,
    required this.maxGrade,
    this.feedback,
    this.attachments = const [],
  });

  bool get isGraded => status.toUpperCase() == 'GRADED';
  bool get isReturned => status.toUpperCase() == 'RETURNED';
  bool get isDraft => status.toUpperCase() == 'DRAFT';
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

/// A file the member picked but has not uploaded yet.
class _PendingUpload {
  final String name;
  final String mime;
  final Uint8List bytes;

  const _PendingUpload({
    required this.name,
    required this.mime,
    required this.bytes,
  });
}

/// What the submission sheet returns: existing attachments to keep,
/// plus the newly picked files (to be uploaded via the presigned flow).
class _SubmissionSelection {
  final List<SubmissionAttachment> existing;
  final List<_PendingUpload> pending;

  const _SubmissionSelection({required this.existing, required this.pending});
}

/// Member Submission Management — connected to the backend, role-aware.
///
/// MEMBER (default — or `isStaff: false`):
///   • GET  /api/v1/tasks/{id}/submissions/me  → my submission (+ status)
///   • POST /api/v1/tasks/{id}/submissions     → submit (≥1 attachment)
///   • PUT  /api/v1/submissions/{id}           → update/resubmit
///   • POST /api/v1/workspaces/{id}/assets/upload → every attachment
///     (presigned PUT — exactly the same flow as the user photo)
///   • GET  /api/v1/workspaces/{id}/assets/{id} → open/download any file
///
/// STAFF (ADMIN / MODERATOR — detected via GET /workspaces/{id}/role, or
/// passed in as `isStaff: true`):
///   • GET  /api/v1/tasks/{id}/submissions     → all submissions
///   • POST /api/v1/submissions/{id}/grade     → grade + feedback
///   • GET download URL for every attachment
///
/// No `DELETE /submissions/{id}` exists; members never see other members'
/// submissions or grading controls. The note field is client-side only
/// (SubmitTaskRequest has no note field).
///
/// Update rule: submission exists && status != GRADED && now < task.deadline
/// (a RETURNED submission may always be updated). Otherwise read-only.
class MemberSubmissionManagementScreen extends StatefulWidget {
  final WorkspaceModel workspace;
  final WorkspaceTask task;

  /// When null, the role is fetched from the backend
  /// (GET /api/v1/workspaces/{id}/role) and the screen adapts to it.
  final bool? isStaff;

  const MemberSubmissionManagementScreen({
    super.key,
    required this.workspace,
    required this.task,
    this.isStaff,
  });

  @override
  State<MemberSubmissionManagementScreen> createState() =>
      _MemberSubmissionManagementScreenState();
}

class _MemberSubmissionManagementScreenState
    extends State<MemberSubmissionManagementScreen> {
  final TextEditingController _noteController = TextEditingController();
  late final WorkspaceService _service;

  // Role resolution
  bool? _isStaff;
  bool _resolvingRole = true;

  // Member state (raw submission + UI wrapper)
  TaskSubmission? _mySubmission;
  _MemberSubmission? _submission;
  bool _loadingSubmission = false;
  bool _submitting = false;

  // Staff state
  List<TaskSubmission> _submissions = [];
  bool _loadingSubmissions = false;
  bool _grading = false;
  Map<String, String> _memberNames = {};

  @override
  void initState() {
    super.initState();
    _service = WorkspaceService();
    _resolveRole();
  }

  @override
  void dispose() {
    _noteController.dispose();
    _service.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Role resolution
  // -------------------------------------------------------------------------

  Future<void> _resolveRole() async {
    final explicit = widget.isStaff;
    if (explicit != null) {
      setState(() {
        _isStaff = explicit;
        _resolvingRole = false;
      });
      _loadForRole();
      return;
    }
    setState(() => _resolvingRole = true);
    try {
      final role = await _service.getMyRole(widget.workspace.id);
      if (!mounted) return;
      setState(() {
        _isStaff = role != WorkspaceRole.member;
        _resolvingRole = false;
      });
      _loadForRole();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isStaff = false;
        _resolvingRole = false;
      });
      _loadForRole();
    }
  }

  Future<void> _loadForRole() async {
    if (_isStaff == true) {
      await _loadSubmissions();
    } else {
      await _loadMySubmission();
    }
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

  bool get _isReturned => _submission?.isReturned ?? false;

  /// May update/resubmit only when a submission exists, not graded,
  /// and (before the deadline OR returned by the instructor).
  bool get _canResubmit =>
      _hasSubmission && !_isGraded && (!_pastDeadline || _isReturned);

  /// May create a brand-new submission only before the deadline.
  bool get _canSubmit => !_hasSubmission && !_pastDeadline;

  String _deadlineText() => _deadline == null
      ? context.l10n.noDueDate
      : (_pastDeadline
          ? context.l10n.dueOnPassed(_formatDateTime(context, _deadline!))
          : context.l10n.dueOn(_formatDateTime(context, _deadline!)));


  String _visibilityText() =>
      widget.task.visibility.toUpperCase() == 'PRIVATE' ? context.l10n.visibilityPrivate : context.l10n.visibilityPublic;

  // -------------------------------------------------------------------------
  // Member: load my submission
  // -------------------------------------------------------------------------

  Future<void> _loadMySubmission() async {
    setState(() => _loadingSubmission = true);
    try {
      final mine = await _service.getMySubmission(widget.task.id);
      if (!mounted) return;
      setState(() {
        _mySubmission = mine;
        _submission = mine == null ? null : _toUiSubmission(mine);
        _loadingSubmission = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingSubmission = false);
    }
  }

  _MemberSubmission _toUiSubmission(TaskSubmission s) {
    return _MemberSubmission(
      status: s.status,
      submittedAt: s.submittedAt ?? DateTime.now(),
      gradedAt: s.gradedAt,
      grade: s.isGraded ? s.grade : null,
      maxGrade: widget.task.points > 0 ? widget.task.points.toDouble() : 0.0,
      feedback: s.feedback.trim().isEmpty ? null : s.feedback,
      attachments: [
        for (final a in s.attachments)
          if (a.fileName.isNotEmpty)
            _SubmissionAttachment(
              fileName: a.fileName,
              icon: _iconForMime(a.fileType),
              color: _colorForMime(a.fileType, NexusScope.of(context)),
            ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Member: submit / resubmit (real uploads + POST/PUT)
  // -------------------------------------------------------------------------

  Future<void> _openSubmissionSheet() async {
    if (_submitting) return;
    final isResubmit = _hasSubmission;

    final selection = await showModalBottomSheet<_SubmissionSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _SubmissionSheet(
        title: isResubmit ? context.l10n.resubmitSubmission : context.l10n.submitSubmission,
        initialAttachments: _mySubmission?.attachments ?? const [],
      ),
    );

    if (selection == null || !mounted) return;

    final allChoices = selection.pending.isNotEmpty ||
        selection.existing.isNotEmpty;
    if (!allChoices) {
      _showMessage(context.l10n.addAtLeastOneAttachment);
      return;
    }

    setState(() => _submitting = true);

    try {
      // 1) Upload every newly picked file through the presigned flow
      //    (same as the user photo: get upload URL → PUT bytes → asset id).
      final uploaded = <SubmissionAttachment>[];
      for (final file in selection.pending) {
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

      // 2) PUT/POST sets the WHOLE attachment list → keep existing + new.
      final all = <SubmissionAttachment>[
        ...selection.existing,
        ...uploaded,
      ];

      final TaskSubmission result;
      if (isResubmit) {
        result = await _service.updateSubmission(
          submissionId: _mySubmission!.id,
          attachments: all,
        );
      } else {
        result = await _service.submitTask(
          taskId: widget.task.id,
          attachments: all,
        );
      }

      if (!mounted) return;
      setState(() {
        _mySubmission = result;
        _submission = _toUiSubmission(result);
        _submitting = false;
        _noteController.clear();
      });

      if (result.isGraded) {
        _showMessage(
            context.l10n.submittedAndReviewed(
                _formatGrade(result.grade, widget.task.points.toDouble())));
      } else if (result.isReturned) {
        _showMessage(context.l10n.submissionReturnedByYourInstructorUpdate);
      } else if (result.isDraft) {
        _showMessage(context.l10n.draftSaved);
      } else {
        _showMessage(
            isResubmit ? context.l10n.submissionResubmitted : context.l10n.submissionSubmitted);
      }

      // Let the Tasks list refresh this task's badge.
      Navigator.pop(
        context,
        MemberSubmissionResult(changed: true, status: result.status),
      );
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

  // -------------------------------------------------------------------------
  // Staff: list + grade
  // -------------------------------------------------------------------------

  Future<void> _loadSubmissions() async {
    setState(() => _loadingSubmissions = true);
    try {
      final page = await _service.listSubmissions(widget.task.id, pageSize: 50);
      final ids = page.submissions.map((s) => s.userId).toList();
      final names = await _service.getUserNamesBatch(ids);
      if (!mounted) return;
      setState(() {
        _submissions = page.submissions;
        _memberNames = names;
        _loadingSubmissions = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingSubmissions = false);
      _showMessage(context.l10n.couldNotLoadTheSubmissions);
    }
  }

  Future<void> _openGradeSheet(TaskSubmission submission) async {
    if (_grading) return;

    final gradeController = TextEditingController();
    final feedbackController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.reviewPerson(_memberName(submission.userId))),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: gradeController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: context.l10n.grade,
                hintText: '0 - ${widget.task.points}',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TypingDirection(
              controller: feedbackController,
              builder: (_, typingDirection) => TextField(
                textDirection: typingDirection,
              controller: feedbackController,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: context.l10n.feedbackOptional,
                border: OutlineInputBorder(),
              ),
            )),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              context.l10n.saveGrade,
              style: TextStyle(
                color: NexusScope.of(context).accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;

    final grade = double.tryParse(gradeController.text.trim());
    if (grade == null) {
      _showMessage(context.l10n.enterAValidGrade);
      return;
    }

    setState(() => _grading = true);
    try {
      await _service.gradeSubmission(
        submissionId: submission.id,
        grade: grade,
        feedback: feedbackController.text.trim(),
      );
      if (!mounted) return;
      setState(() => _grading = false);
      _showMessage(context.l10n.gradeSaved);
      _loadSubmissions();
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _grading = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _grading = false);
      _showMessage(context.l10n.couldNotGradeTheSubmission);
    }
  }

  String _memberName(String userId) =>
      _memberNames[userId] ?? (userId.isEmpty ? context.l10n.student : userId);

  // -------------------------------------------------------------------------
  // Files (open / download — same as the user photo URL flow)
  // -------------------------------------------------------------------------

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
      final uri = Uri.tryParse(info.url);
      if (uri == null) {
        _showMessage(context.l10n.invalidDownloadLink);
        return;
      }
      // Presigned with a Docker-internal host (minio-service) → fetch the
      // bytes in-app (Host header intact → signature valid) and open
      // locally; otherwise hand the URL to the browser.
      if (uri.host == 'minio-service' || uri.host == 'minio') {
        await _downloadAndOpen(info);
        return;
      }
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        _showMessage(context.l10n.couldNotOpenTheFile);
      }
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
        // open_filex's OpenResult.message is a non-nullable String.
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
    final staff = _isStaff ?? false;
    return Scaffold(
      backgroundColor: NexusScope.of(context).ground,
      appBar: AppBar(
        backgroundColor: NexusScope.of(context).ground,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleSpacing: 0,
        leading: IconButton(
          icon: Icon(Icons.chevron_left_rounded, color: NexusScope.of(context).ink),
          onPressed: () => Navigator.pop(
            context,
            MemberSubmissionResult(
              changed: true,
              status: _mySubmission?.status ?? '',
            ),
          ),
        ),
        title: Stack(
          alignment: Alignment.center,
          children: [

            Text(
              staff ? context.l10n.subStatTotalSubmissions : context.l10n.taskDetails2,
              style: TextStyle(
                color: NexusScope.of(context).ink,
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
      body: _resolvingRole
          ? Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: NexusScope.of(context).accent,
              ),
            )
          : RefreshIndicator(
              onRefresh: _loadForRole,
              child: ListView(
                padding: EdgeInsets.zero,
                physics: const AlwaysScrollableScrollPhysics(),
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
                        if (staff)
                          _staffSubmissionsView()
                        else if (_loadingSubmission)
                          Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: NexusScope.of(context).accent,
                              ),
                            ),
                          )
                        else if (!_hasSubmission)
                          _notSubmittedView()
                        else
                          _submittedView(),
                      ],
                    ),
                  ),
                ],
              ),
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
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(NexusRadius.lg)),
        boxShadow: [
          BoxShadow(
            color: NexusScope.of(context).ink.withValues(alpha: 0.06),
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
                text: widget.task.isDelivered ? context.l10n.stagePublished : context.l10n.stageDraft,
                background: widget.task.isDelivered
                    ? NexusScope.of(context).glassBorder
                    : NexusScope.of(context).glassBorder,
                foreground: NexusScope.of(context).ink3,
              ),
              _metaBadge(
                text: _deadlineText(),
                icon: Icons.schedule_rounded,
                background: NexusScope.of(context).glassBorder,
                foreground: NexusScope.of(context).ink2,
              ),
              _metaBadge(
                text: context.l10n.pointsCount(widget.task.points),
                icon: Icons.scoreboard_outlined,
                background: NexusScope.of(context).glassBorder,
                foreground: NexusScope.of(context).ink2,
              ),
              _metaBadge(
                text: _visibilityText(),
                icon: widget.task.visibility.toUpperCase() == 'PRIVATE'
                    ? Icons.lock_outline_rounded
                    : Icons.public_rounded,
                background: NexusScope.of(context).glassBorder,
                foreground: NexusScope.of(context).ink2,
              ),
            ],
          ),
          const SizedBox(height: 14),
          ContentText(
            widget.task.title,
            style: AppTypography.asSerif(TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: NexusScope.of(context).ink,
              height: 1.15,
            )),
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
        borderRadius: BorderRadius.circular(NexusRadius.sm),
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
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Description + task Attachments (REAL materials from the API)
  // -------------------------------------------------------------------------

  Widget _descriptionCard() {
    final description = widget.task.description.trim().isEmpty
        ? context.l10n.noDescriptionProvidedForThisTask
        : widget.task.description;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: NexusScope.of(context).ground,
        borderRadius: BorderRadius.circular(NexusRadius.md),
      ),
      child: ContentText(
        description,
        style: TextStyle(
          fontSize: 14,
          height: 1.5,
          color: NexusScope.of(context).ink,
        ),
      ),
    );
  }

  List<_TaskMaterial> get _materials => [
        for (final m in widget.task.materials)
          _TaskMaterial(
            title: m.fileName.isEmpty ? context.l10n.file : m.fileName,
            subtitle: m.sizeBytes > 0 ? _sizeLabel(m.sizeBytes) : '',
            icon: _iconForMime(m.fileType),
            color: _colorForMime(m.fileType, NexusScope.of(context)),
            showDownload: m.assetId.isNotEmpty,
          ),
      ];

  Widget _attachmentsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.attachments,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: NexusScope.of(context).ink,
          ),
        ),
        const SizedBox(height: 10),
        if (_materials.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 22),
            decoration: BoxDecoration(
              color: NexusScope.of(context).ground,
              borderRadius: BorderRadius.circular(NexusRadius.md),
            ),
            child: Text(
              context.l10n.noAttachments,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: NexusScope.of(context).ink3),
            ),
          )
        else
          for (final material in _materials) ...[
            _materialTile(material),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _materialTile(_TaskMaterial material) {
    return InkWell(
      onTap: material.showDownload ? () => _openMaterial(material) : null,
      borderRadius: BorderRadius.circular(NexusRadius.md),
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: NexusScope.of(context).ground,
          borderRadius: BorderRadius.circular(NexusRadius.md),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(NexusRadius.sm),
              ),
              alignment: Alignment.center,
              child: Icon(material.icon, size: 20, color: material.color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ContentText(
                    material.title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: NexusScope.of(context).ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    material.subtitle,
                    style: TextStyle(
                        fontSize: 12, color: NexusScope.of(context).ink3),
                  ),
                ],
              ),
            ),
            if (material.showDownload)
              Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.download_outlined,
                    size: 20, color: NexusScope.of(context).ink2),
              ),
          ],
        ),
      ),
    );
  }

  void _openMaterial(_TaskMaterial material) {
    // Find the real material by title and open its asset.
    for (final m in widget.task.materials) {
      final title = m.fileName.isEmpty ? context.l10n.file : m.fileName;
      if (title == material.title) {
        _openAsset(m.assetId);
        return;
      }
    }
  }

  // -------------------------------------------------------------------------
  // STAFF: all submissions + grading
  // -------------------------------------------------------------------------

  Widget _staffSubmissionsView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.submissionsCount(_submissions.length),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: NexusScope.of(context).ink,
          ),
        ),
        const SizedBox(height: 10),
        if (_loadingSubmissions)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: NexusScope.of(context).accent,
              ),
            ),
          )
        else if (_submissions.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 26),
            decoration: BoxDecoration(
              color: NexusScope.of(context).ground,
              borderRadius: BorderRadius.circular(NexusRadius.md),
            ),
            child: Column(
              children: [
                Icon(Icons.inbox_outlined, size: 26, color: NexusScope.of(context).ink3),
                SizedBox(height: 8),
                Text(
                  context.l10n.noSubmissionsYet,
                  style: TextStyle(fontSize: 13, color: NexusScope.of(context).ink3),
                ),
              ],
            ),
          )
        else
          for (final s in _submissions) ...[
            _staffSubmissionCard(s),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _staffSubmissionCard(TaskSubmission submission) {
    final graded = submission.isGraded;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(NexusRadius.md),
        border: Border.all(color: NexusScope.of(context).glassBorder),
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
                    Text(
                      _memberName(submission.userId),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: NexusScope.of(context).ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      submission.submittedAt == null
                          ? context.l10n.noSubmissionTime
                          : context.l10n.submittedWhen(
                              _formatDateTime(context, submission.submittedAt!),
                            ),
                      style: TextStyle(
                        fontSize: 12,
                        color: NexusScope.of(context).ink3,
                      ),
                    ),
                  ],
                ),
              ),
              _statusChip(
                status: submission.status,
                grade: submission.grade,
                maxGrade:
                    widget.task.points > 0 ? widget.task.points.toDouble() : 0,
              ),
            ],
          ),
          if (submission.attachments.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in submission.attachments)
                  if (a.fileName.isNotEmpty)
                    InkWell(
                      onTap:
                          a.assetId.isEmpty ? null : () => _openAsset(a.assetId),
                      borderRadius: BorderRadius.circular(NexusRadius.sm),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: NexusScope.of(context).ground,
                          borderRadius: BorderRadius.circular(NexusRadius.sm),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _iconForMime(a.fileType),
                              size: 15,
                              color: _colorForMime(a.fileType, NexusScope.of(context)),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              a.fileName,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: NexusScope.of(context).ink2,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.download_outlined,
                              size: 13,
                              color: NexusScope.of(context).ink2,
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ],
          if (graded && submission.feedback.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '“${submission.feedback.trim()}”',
              style: TextStyle(
                fontSize: 13,
                fontStyle: FontStyle.italic,
                color: NexusScope.of(context).ink3,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _grading || graded
                  ? null
                  : () => _openGradeSheet(submission),
              style: ElevatedButton.styleFrom(
                backgroundColor: NexusScope.of(context).accent,
                disabledBackgroundColor: graded
                    ? NexusScope.of(context).successSoft
                    : NexusScope.of(context).soft,
                disabledForegroundColor:
                    graded ? NexusScope.of(context).success : Colors.white,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: const StadiumBorder(),
              ),
              child: Text(
                graded ? context.l10n.subStatGraded : context.l10n.gradeSubmission2,
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // MEMBER — NOT submitted: upload box + note + submit (matches reference)
  // -------------------------------------------------------------------------

  Widget _notSubmittedView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.myWork2,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: NexusScope.of(context).ink,
          ),
        ),
        const SizedBox(height: 10),
        _uploadBox(),
        const SizedBox(height: 20),
        _noteSection(),
        const SizedBox(height: 16),
        if (_canSubmit)
          _primaryButton(
            label: _submitting ? context.l10n.uploadingEllipsis : context.l10n.submitTask2,
            onPressed: _submitting ? () {} : _openSubmissionSheet,
          )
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
        borderRadius: BorderRadius.circular(NexusRadius.md),
        border: Border.all(
          color: NexusScope.of(context).inputBorder,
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
            decoration: BoxDecoration(
              color: NexusScope.of(context).accent,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.upload_file_rounded,
                size: 22, color: Colors.white),
          ),
          const SizedBox(height: 12),
          Text(
            context.l10n.uploadSubmission,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: NexusScope.of(context).ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.addAtLeastOneFileTo,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: NexusScope.of(context).ink3, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _noteSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.note,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: NexusScope.of(context).ink,
          ),
        ),
        const SizedBox(height: 8),
        TypingDirection(
          controller: _noteController,
          builder: (_, typingDirection) => TextField(
            textDirection: typingDirection,
          controller: _noteController,
          minLines: 3,
          maxLines: 5,
          decoration: InputDecoration(
            hintText: context.l10n.addANoteForYourInstructor,
            hintStyle: TextStyle(color: NexusScope.of(context).ink3, fontSize: 14),
            filled: true,
            fillColor: NexusScope.of(context).ground,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(NexusRadius.md),
              borderSide: BorderSide.none,
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          ),
        )),
        const SizedBox(height: 4),
        Text(
          context.l10n.noteIsKeptOnThisScreen,
          style: TextStyle(fontSize: 12, color: NexusScope.of(context).ink3),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // MEMBER — already submitted: details + resubmit / read-only
  // -------------------------------------------------------------------------

  Widget _submittedView() {
    final submission = _submission!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _lockBanner(),
        const SizedBox(height: 16),
        Text(
          context.l10n.mySubmission,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: NexusScope.of(context).ink,
          ),
        ),
        const SizedBox(height: 10),
        _submissionCard(submission),
        const SizedBox(height: 20),
        if (_canResubmit)
          _primaryButton(
            label: _submitting ? context.l10n.uploadingEllipsis : context.l10n.resubmitUpdateSubmission,
            onPressed: _submitting ? () {} : _openSubmissionSheet,
          )
        else
          _lockedHint(),
        if (submission.isGraded) ...[
          const SizedBox(height: 16),
          Text(
            context.l10n.gradeFeedback,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: NexusScope.of(context).ink,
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
    final bool returned = _isReturned;
    final String title;
    final String subtitle;
    final Color bg;
    final Color fg;
    final IconData icon;

    if (graded) {
      title = context.l10n.subStatGraded;
      subtitle = context.l10n.thisSubmissionHasBeenGradedAnd;
      bg = NexusScope.of(context).successSoft;
      fg = NexusScope.of(context).success;
      icon = Icons.check_circle_outline_rounded;
    } else if (returned) {
      title = context.l10n.stageReturned;
      subtitle = context.l10n.sentBackUpdateBelow;
      final amber = nexusToneColors(NexusTone.amber, NexusScope.of(context));
      bg = amber.bg;
      fg = amber.fg;
      icon = Icons.replay_rounded;
    } else if (_pastDeadline) {
      title = context.l10n.lockedDeadlinePassed;
      subtitle = context.l10n.theDeadlineHasPassedThisSubmission;
      bg = NexusScope.of(context).glassBorder;
      fg = NexusScope.of(context).ink3;
      icon = Icons.lock_outline_rounded;
    } else {
      title = context.l10n.subStatSubmitted;
      subtitle = context.l10n.youCanResubmitBeforeDeadline;
      bg = NexusScope.of(context).glassBorder;
      fg = NexusScope.of(context).ink3;
      icon = Icons.schedule_rounded;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(NexusRadius.md),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ContentText(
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
                  style: TextStyle(fontSize: 13, color: fg),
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
        borderRadius: BorderRadius.circular(NexusRadius.md),
        border: Border.all(color: NexusScope.of(context).glassBorder),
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
                    Text(
                      context.l10n.you,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: NexusScope.of(context).ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.l10n.submittedWhen(
                        _formatDateTime(context, submission.submittedAt),
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: NexusScope.of(context).ink3,
                      ),
                    ),
                  ],
                ),
              ),
              _statusChip(
                status: submission.status,
                grade: submission.grade,
                maxGrade: submission.maxGrade,
              ),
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
        ],
      ),
    );
  }

  Widget _statusChip({
    required String status,
    double? grade,
    double maxGrade = 0,
  }) {
    final String upper = status.toUpperCase();
    final Color bg;
    final Color fg;
    final IconData icon;
    final String text;

    if (upper == 'GRADED') {
      bg = NexusScope.of(context).successSoft;
      fg = NexusScope.of(context).success;
      icon = Icons.check_circle_outline_rounded;
      final g = grade != null ? _formatGrade(grade, maxGrade) : '';
      text = g.isEmpty
          ? context.l10n.subStatGraded
          : '${context.l10n.subStatGraded} · $g';
    } else if (upper == 'RETURNED') {
      final amber = nexusToneColors(NexusTone.amber, NexusScope.of(context));
      bg = amber.bg;
      fg = amber.fg;
      icon = Icons.replay_rounded;
      text = context.l10n.stageReturned;
    } else if (upper == 'DRAFT') {
      bg = NexusScope.of(context).glassBorder;
      fg = NexusScope.of(context).ink3;
      icon = Icons.edit_outlined;
      text = context.l10n.stageDraft;
    } else {
      bg = NexusScope.of(context).glassBorder;
      fg = NexusScope.of(context).ink3;
      icon = Icons.schedule_rounded;
      text = context.l10n.subStatSubmitted;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(NexusRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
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
        color: NexusScope.of(context).ground,
        borderRadius: BorderRadius.circular(NexusRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${submission.grade != null ? submission.grade!.toStringAsFixed(0) : '–'}/${submission.maxGrade.toStringAsFixed(0)}',
            style: AppTypography.asSerif(TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: NexusScope.of(context).ink,
            )),
          ),
          if (submission.feedback != null &&
              submission.feedback!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '"${submission.feedback}"',
              style: TextStyle(
                fontSize: 13,
                fontStyle: FontStyle.italic,
                color: NexusScope.of(context).ink3,
                height: 1.4,
              ),
            ),
          ],
          if (submission.gradedAt != null) ...[
            const SizedBox(height: 8),
            Text(
              context.l10n.reviewedOn(_formatDateTime(context, submission.gradedAt!)),
              style: TextStyle(fontSize: 12, color: NexusScope.of(context).ink3),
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
        color: NexusScope.of(context).ground,
        borderRadius: BorderRadius.circular(NexusRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(attachment.icon, size: 15, color: attachment.color),
          const SizedBox(width: 6),
          Text(
            attachment.fileName,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: NexusScope.of(context).ink2,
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
        color: NexusScope.of(context).glassBorder,
        borderRadius: BorderRadius.circular(NexusRadius.md),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline_rounded, size: 18, color: NexusScope.of(context).ink3),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.theDeadlineHasPassedYouCan,
              style: TextStyle(fontSize: 13, color: NexusScope.of(context).ink3),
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
          backgroundColor: NexusScope.of(context).accent,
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

  // -------------------------------------------------------------------------
  // Helpers
  // -------------------------------------------------------------------------

  String _formatGrade(double grade, double maxGrade) {
    final g = grade.toStringAsFixed(0);
    final m = maxGrade.toStringAsFixed(0);
    return '$g/$m';
  }

  String _sizeLabel(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Bottom sheet used to submit or resubmit a submission (choose attachments).
///
/// Backend mapping:
///   - Submit: POST /tasks/{id}/submissions   { attachments: [...] } (≥1)
///   - Update: PUT  /submissions/{id}         { attachments: [...] } (≥1)
/// The sheet only CHOOSES files (existing + newly picked). The actual
/// presigned upload + POST/PUT happens on the screen after the sheet closes.
class _SubmissionSheet extends StatefulWidget {
  final String title;
  final List<SubmissionAttachment> initialAttachments;

  const _SubmissionSheet({
    required this.title,
    this.initialAttachments = const [],
  });

  @override
  State<_SubmissionSheet> createState() => _SubmissionSheetState();
}

class _SubmissionSheetState extends State<_SubmissionSheet> {
  late final List<SubmissionAttachment> _existing = List.of(widget.initialAttachments);
  final List<_PendingUpload> _pending = [];

  bool get _canConfirm => _existing.isNotEmpty || _pending.isNotEmpty;

  Future<void> _addFile() async {
    final result = await pickFilesOrMedia(
      context,
      allowMultiple: true,
    );
    if (result == null || !mounted) return;

    const maxBytes = 50 * 1024 * 1024;
    String? error;
    for (final file in result.files) {
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        error = context.l10n.couldNotReadNamed(file.name);
        continue;
      }
      if (bytes.length > maxBytes) {
        error = '${file.name} is larger than 50MB.';
        continue;
      }
      setState(() {
        _pending.add(
          _PendingUpload(
            name: file.name,
            mime: WorkspaceService.mimeFor(file.name, file.extension),
            bytes: bytes,
          ),
        );
      });
    }
    if (error != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
  }

  void _confirm() {
    Navigator.pop(
      context,
      _SubmissionSelection(existing: _existing, pending: _pending),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: NexusScope.of(context).ground,
          borderRadius: BorderRadius.vertical(top: Radius.circular(NexusRadius.lg)),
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
                color: NexusScope.of(context).inputBorder,
                borderRadius: BorderRadius.circular(NexusRadius.xs),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: ContentText(
                      widget.title,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: NexusScope.of(context).ink,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded,
                        color: NexusScope.of(context).ink2),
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
                  Text(
                    context.l10n.attachments,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: NexusScope.of(context).ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!_canConfirm)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        context.l10n.noFilesAttachedYetAddAt,
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(fontSize: 13, color: NexusScope.of(context).ink3),
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final a in _existing) _readOnlyChip(a, keep: true),
                        for (var i = 0; i < _pending.length; i++)
                          _pendingChip(i),
                      ],
                    ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _addFile,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(context.l10n.addAttachment),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: NexusScope.of(context).accent,
                      side: BorderSide(color: NexusScope.of(context).inputBorder),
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
                    backgroundColor: NexusScope.of(context).accent,
                    disabledBackgroundColor: NexusScope.of(context).soft,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    widget.title.contains(context.l10n.resubmit) ? context.l10n.resubmit : context.l10n.submit,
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

  Widget _readOnlyChip(SubmissionAttachment a, {required bool keep}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: NexusScope.of(context).ground,
        borderRadius: BorderRadius.circular(NexusRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _iconForMime(a.fileType),
            size: 15,
            color: _colorForMime(a.fileType, NexusScope.of(context)),
          ),
          const SizedBox(width: 6),
          Text(
            a.fileName.isEmpty ? context.l10n.file : a.fileName,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: NexusScope.of(context).ink2,
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.check_rounded, size: 14, color: NexusScope.of(context).success),
        ],
      ),
    );
  }

  Widget _pendingChip(int index) {
    final file = _pending[index];
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: NexusScope.of(context).ground,
        borderRadius: BorderRadius.circular(NexusRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _iconForMime(file.mime),
            size: 15,
            color: _colorForMime(file.mime, NexusScope.of(context)),
          ),
          const SizedBox(width: 6),
          ContentText(
            file.name,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: NexusScope.of(context).ink2,
            ),
          ),
          InkWell(
            onTap: () => setState(() => _pending.removeAt(index)),
            borderRadius: BorderRadius.circular(NexusRadius.sm),
            child: Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.close_rounded,
                  size: 16, color: NexusScope.of(context).accent),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// File-type icon / color helpers (visual only)
// ---------------------------------------------------------------------------

IconData _iconForMime(String mime) {
  final m = mime.toLowerCase();
  if (m.contains('pdf')) return Icons.picture_as_pdf_outlined;
  if (m.contains('image')) return Icons.image_outlined;
  if (m.contains('zip') || m.contains('tar') || m.contains('gzip')) {
    return Icons.folder_zip_outlined;
  }
  if (m.contains('word') || m.contains('msword')) {
    return Icons.description_outlined;
  }
  if (m.contains('sheet') || m.contains('excel') || m.contains('csv')) {
    return Icons.table_chart_outlined;
  }
  if (m.contains('presentation') || m.contains('powerpoint')) {
    return Icons.slideshow_outlined;
  }
  if (m.contains('text') || m.contains('json') || m.contains('xml')) {
    return Icons.article_outlined;
  }
  return Icons.insert_drive_file_outlined;
}

/// File-type tint from the shared kit tones, so it follows light and dark
/// (A1: these were fixed hex values).
Color _colorForMime(String mime, NexusPalette p) {
  final m = mime.toLowerCase();
  final NexusTone tone;
  if (m.contains('pdf')) {
    tone = NexusTone.pink;
  } else if (m.contains('image')) {
    tone = NexusTone.blue;
  } else if (m.contains('zip') || m.contains('tar') || m.contains('gzip')) {
    tone = NexusTone.amber;
  } else if (m.contains('sheet') || m.contains('excel') || m.contains('csv')) {
    tone = NexusTone.mint;
  } else if (m.contains('presentation')) {
    tone = NexusTone.coral;
  } else {
    tone = NexusTone.neutral;
  }
  return nexusToneColors(tone, p).fg;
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
// Helpers
// ---------------------------------------------------------------------------

/// "Dec 23 · 7:59 PM" / "23 ديسمبر · 7:59 م" (was English-only).
String _formatDateTime(BuildContext context, DateTime d) =>
    formatDeadlineDate(d, context.l10n.localeName);
