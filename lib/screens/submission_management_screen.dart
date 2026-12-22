import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../utils/bounded_concurrency.dart';
import '../widgets/current_user_avatar.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../utils/text_direction.dart';

/// Result of a grading action from the grade sheet.
class _GradeSheetResult {
  final double grade;
  final String feedback;

  const _GradeSheetResult({required this.grade, required this.feedback});
}

/// Filter tabs for the submissions list (All / Graded / Not Graded).
enum _SubmissionTab { graded, notGraded, notSubmitted }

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

  /// For tests; the screen makes its own otherwise.
  final WorkspaceService? service;

  const SubmissionManagementScreen({
    super.key,
    required this.workspace,
    required this.task,
    this.service,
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

  /// Workspace members with the student role: everyone expected to hand
  /// in a published task (visibility doesn't restrict who submits). Null
  /// when the member list couldn't be loaded; the screen then says so
  /// instead of guessing.
  List<WorkspaceMember>? _students;

  /// Submissions actually handed in (a DRAFT one is not).
  Iterable<TaskSubmission> get _handedIn => _submissions.where((s) => !s.isDraft);

  /// Students with no handed-in submission. The page used to show only
  /// who submitted, with "100%" meaning 1 of 1 submissions graded while
  /// 2 of 3 students had not submitted at all.
  List<WorkspaceMember> get _notSubmitted {
    final students = _students;
    if (students == null) return const [];
    final done = _handedIn.map((s) => s.userId.trim()).toSet();
    return students.where((m) => !done.contains(m.userId.trim())).toList();
  }

  /// Opens on the work waiting for a review (there is no "All" tab: three
  /// tabs with counts fit on a phone, four overlapped).
  _SubmissionTab _tab = _SubmissionTab.notGraded;

  /// Members who haven't handed in are "Missing" only once the deadline
  /// has passed; before it they are "Not yet" (they can still hand in).
  /// A task without a deadline never makes anyone missing.
  bool get _deadlinePassed {
    final deadline = widget.task.deadline ??
        WorkspaceTask.getCachedDeadline(widget.task.id);
    return deadline != null && DateTime.now().isAfter(deadline);
  }

  /// The submissions shown for the active filter tab.
  List<TaskSubmission> get _filteredSubmissions {
    switch (_tab) {
      case _SubmissionTab.graded:
        return _submissions.where((s) => s.isGraded).toList();
      case _SubmissionTab.notGraded:
        return _submissions.where((s) => !s.isGraded).toList();
      case _SubmissionTab.notSubmitted:
        return const [];
    }
  }

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? WorkspaceService();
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
      // Every page: the counts and the "Not submitted" list need all of
      // them. Members load at the same time (optional: on failure the
      // screen says the missing list is unavailable).
      final results = await Future.wait<Object?>([
        _loadAllSubmissions(),
        _loadStudents(),
      ]);
      if (!mounted) return;
      setState(() {
        _submissions = results[0] as List<TaskSubmission>;
        _students = results[1] as List<WorkspaceMember>?;
        _hasMore = false;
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

  Future<List<TaskSubmission>> _loadAllSubmissions() async {
    final all = <TaskSubmission>[];
    for (var page = 1; page <= 20; page++) {
      final res = await _service.listSubmissions(
        widget.task.id,
        page: page,
        pageSize: 50,
      );
      all.addAll(res.submissions);
      if (!res.hasMore || res.submissions.isEmpty) break;
    }
    return all;
  }

  Future<List<WorkspaceMember>?> _loadStudents() async {
    try {
      final all = <WorkspaceMember>[];
      for (var page = 1; page <= 20; page++) {
        final res = await _service.listMembers(
          widget.workspace.id,
          page: page,
          pageSize: 100,
        );
        all.addAll(res.members);
        if (!res.hasMore || res.members.isEmpty) break;
      }
      return all.where((m) => !m.role.isStaff).toList();
    } catch (e) {
      debugPrint('SUBMISSIONS: members unavailable: ${e.runtimeType}');
      return null;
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
      _showMessage(context.l10n.couldNotLoadMoreSubmissions);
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
    // Names for submitters and for students who haven't submitted (the
    // member list carries ids and roles, not names).
    final missing = [
      ..._submissions.map((s) => s.userId),
      ..._notSubmitted.map((m) => m.userId),
    ]
        .map((id) => id.trim())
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
    final ids = [
      ..._submissions.map((s) => s.userId),
      ..._notSubmitted.map((m) => m.userId),
    ]
        .map((id) => id.trim())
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
    return context.l10n.student;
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
      _showMessage(context.l10n.submissionGraded);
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

  // ---------------------------------------------------------------------------
  // Attachment download (presigned URL → bytes → system viewer)
  // ---------------------------------------------------------------------------

  Future<void> _downloadAttachment(SubmissionAttachment attachment) async {
    final assetId = attachment.assetId.trim();
    if (assetId.isEmpty) {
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

  /// "Not submitted" only when the member list is known.
  List<_SubmissionTab> get _tabOrder => [
        _SubmissionTab.notGraded,
        _SubmissionTab.graded,
        if (_students != null) _SubmissionTab.notSubmitted,
      ];

  int _countFor(_SubmissionTab tab) => switch (tab) {
        _SubmissionTab.graded => _gradedCount,
        _SubmissionTab.notGraded => _submissions.length - _gradedCount,
        _SubmissionTab.notSubmitted => _notSubmitted.length,
      };

  String _tabLabel(_SubmissionTab tab) => switch (tab) {
        _SubmissionTab.graded => context.l10n.subTabGraded,
        _SubmissionTab.notGraded => context.l10n.subTabNotGraded,
        _SubmissionTab.notSubmitted => _deadlinePassed
            ? context.l10n.subTabNotSubmitted
            : context.l10n.subTabNotYet,
      };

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
                title: context.l10n.submissionManagement,
                subtitle: widget.task.points > 0
                    ? '\u2068${widget.task.title}\u2069 · ${context.l10n.pointsCount(widget.task.points)}'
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
                          title: context.l10n.couldNotLoadSubmissions,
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
                      labels: [for (final t in _tabOrder) _tabLabel(t)],
                      counts: [for (final t in _tabOrder) _countFor(t)],
                      selected: _tabOrder.indexOf(_tab),
                      onChanged: (i) => setState(() => _tab = _tabOrder[i]),
                    ),
                  ),
                  if (_students == null) ...[
                    const SizedBox(height: 10),
                    Text(
                      context.l10n.subMembersUnavailable,
                      style: NexusText.cap(NexusScope.of(context)),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (_tab == _SubmissionTab.notSubmitted)
                    ..._notSubmittedList()
                  else if (submissions.isEmpty)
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
                      label: context.l10n.loadMore,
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
    final l10n = context.l10n;
    final students = _students;
    final graded = _gradedCount;
    // With the member list: the share of students who handed in.
    // Without it: the share of submissions graded, labelled as such.
    final handedInStudents = students == null
        ? 0
        : _handedIn.map((s) => s.userId.trim()).toSet().length;
    final double share;
    final String ringCaption;
    if (students != null) {
      share = students.isEmpty ? 0 : handedInStudents / students.length;
      ringCaption = l10n.subRingSubmitted;
    } else {
      share = _totalCount == 0 ? 0 : graded / _totalCount;
      ringCaption = l10n.subRingGraded;
    }
    return NexusHeroCard(
      child: Row(
        // The stats are centred against the ring as one block (N9: they
        // used to hug the top, leaving the lower third empty). Inside the
        // block they stay top-aligned, so both numbers share one line even
        // when a label wraps.
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          NexusProgressRing(
            value: share.clamp(0.0, 1.0),
            size: 84,
            // Large text: the centre scales down to stay inside the ring.
            center: Padding(
              padding: const EdgeInsets.all(10),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${(share * 100).round()}%',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                    color: Colors.white,
                  ),
                ),
                Text(
                  ringCaption,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: nexusOnHero,
                  ),
                ),
              ],
            ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: students != null
                      ? _heroStat(
                          l10n.subOfStudents(
                            handedInStudents,
                            students.length,
                          ),
                          l10n.subStatSubmitted,
                        )
                      : _heroStat(
                          '$_totalCount',
                          l10n.subStatTotalSubmissions,
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(child: _heroStat('$graded', l10n.subStatGraded)),
              ],
            ),
          ),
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
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NexusText.headline(NexusScope.of(context)).copyWith(
            color: Colors.white,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        // One word per label: scale down rather than "Submitt / ed".
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: nexusOnHero,
            ),
          ),
        ),
      ],
    );
  }

  String _studentName(WorkspaceMember m) {
    final resolved = _names[m.userId.trim()];
    if (resolved != null && resolved.trim().isNotEmpty) return resolved.trim();
    final own = m.name.trim();
    return own.isNotEmpty ? own : context.l10n.student;
  }

  /// Students who haven't handed in (the "Not submitted" tab).
  List<Widget> _notSubmittedList() {
    final missing = _notSubmitted;
    if (missing.isEmpty) {
      return [
        NexusEmptyCard(
          icon: Icons.task_alt_rounded,
          tone: NexusTone.mint,
          title: context.l10n.subNoneNotSubmitted,
          text: context.l10n.subNoneNotSubmittedBody,
        ),
      ];
    }
    final p = NexusScope.of(context);
    return [
      if (!_deadlinePassed)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            context.l10n.subNotYetHint,
            key: const ValueKey('not-yet-hint'),
            style: NexusText.small(p),
          ),
        ),
      for (final m in missing)
        Padding(
          key: ValueKey('not-submitted-${m.userId}'),
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassSurface(
            radius: 24,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                _avatar(m.userId, _studentName(m)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _studentName(m),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NexusText.strong(p),
                  ),
                ),
                const SizedBox(width: 8),
                // Flexible: a long label shortens with an ellipsis instead of
                // pushing the row past the card.
                Flexible(
                  child: NexusToneChip(
                    label: _deadlinePassed
                        ? context.l10n.subTabNotSubmitted
                        : context.l10n.subTabNotYetChip,
                    tone: _deadlinePassed
                        ? NexusTone.danger
                        : NexusTone.neutral,
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }

  /// Empty state tuned to the active tab (or the whole list when [tab] is
  /// null, i.e. no submissions at all).
  Widget _emptySubmissions(_SubmissionTab? tab) {
    final String heading;
    final String body;
    switch (tab) {
      case _SubmissionTab.graded:
        heading = context.l10n.subNoGraded;
        body = context.l10n.subNoGradedBody;
        break;
      case _SubmissionTab.notGraded:
        heading = context.l10n.subNoUngraded;
        body = context.l10n.subNoUngradedBody;
        break;
      case _SubmissionTab.notSubmitted:
      case null:
        heading = context.l10n.subNoneYet;
        body = context.l10n.subNoneYetBody;
        break;
    }
    // Nothing to review yet, but someone still owes work: one tap to the
    // "Not yet" list (C4).
    final canChase = tab != _SubmissionTab.notSubmitted &&
        tab != _SubmissionTab.graded &&
        _tabOrder.contains(_SubmissionTab.notSubmitted) &&
        _notSubmitted.isNotEmpty;
    return NexusEmptyCard(
      icon: Icons.inbox_outlined,
      tone: NexusTone.maroon,
      title: heading,
      text: body,
      action: canChase
          ? NexusButton(
              key: const ValueKey('submissions-empty-not-yet'),
              label: context.l10n.seeWhoHasntSubmitted,
              leadingIcon: Icons.groups_outlined,
              compact: true,
              onPressed: () =>
                  setState(() => _tab = _SubmissionTab.notSubmitted),
            )
          : null,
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
                  padding: const EdgeInsetsDirectional.only(start: 12),
                  decoration: BoxDecoration(
                    // Start edge, so the bar flips with the text in Arabic.
                    border: BorderDirectional(
                      start: BorderSide(color: p.soft, width: 3),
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
                        ? Text(context.l10n.noAttachments, style: NexusText.cap(p))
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
                    label: submission.isGraded ? context.l10n.regrade : context.l10n.grade,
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
      return at != null ? context.l10n.reviewedOn(_formatDateTime(at)) : context.l10n.subStatGraded;
    }
    if (submission.isReturned) {
      final at = submission.submittedAt;
      return at != null ? 'Returned • submitted ${_formatDateTime(at)}' : context.l10n.stageReturned;
    }
    final at = submission.submittedAt;
    return at != null ? 'Submitted ${_formatDateTime(at)}' : context.l10n.subStatSubmitted;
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
          label: context.l10n.scoreValue(
              _formatGrade(submission.grade, widget.task.points)),
          tone: NexusTone.mint,
        ),
      'RETURNED' => NexusToneChip(label: context.l10n.stageReturned, tone: NexusTone.amber),
      'DRAFT' => NexusToneChip(label: context.l10n.statDraft, tone: NexusTone.neutral),
      _ => NexusToneChip(label: context.l10n.subStatSubmitted, tone: NexusTone.blue),
    };
  }

  /// Real attachment chip: tap to download (presigned URL → bytes → viewer).
  Widget _attachmentChip(SubmissionAttachment attachment) {
    final p = NexusScope.of(context);
    final icon = _iconForAttachment(attachment.fileType, attachment.fileName);
    final c = nexusToneColors(NexusTone.neutral, p);
    return GestureDetector(
      onTap: _grading ? null : () => _downloadAttachment(attachment),
      child: Container(
        height: 26,
        constraints: const BoxConstraints(maxWidth: 190),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(NexusRadius.full),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: c.fg),
            const SizedBox(width: 5),
            // Shrinks to the space left beside the Review button: a fixed
            // 150 px name overflowed the chip on a phone.
            Flexible(
              child: Text(
                attachment.fileName.isEmpty ? context.l10n.file : attachment.fileName,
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

  /// Resolved member name (payload → users/summaries → context.l10n.student).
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
          'GRADED' => NexusToneChip(label: context.l10n.subStatGraded, tone: NexusTone.mint),
          'RETURNED' =>
            NexusToneChip(label: context.l10n.stageReturned, tone: NexusTone.amber),
          'DRAFT' => NexusToneChip(label: context.l10n.statDraft, tone: NexusTone.neutral),
          _ => NexusToneChip(label: context.l10n.subStatSubmitted, tone: NexusTone.blue),
        };
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NexusSheetHeader(
              title: context.l10n.gradeSubmission,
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
                        ContentText(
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
              label: context.l10n.attachments,
              child: submission.attachments.isEmpty
                  ? Text(context.l10n.noAttachments2, style: NexusText.small(p))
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
              label: context.l10n.score,
              error: invalid
                  ? context.l10n.enterAValidScoreFrom('${widget.maxGrade}')
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NexusInput(
                    controller: _gradeController,
                    hintText: context.l10n.enterScore,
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
              label: context.l10n.feedbackComments,
              child: NexusArea(
                controller: _feedbackController,
                hintText: context.l10n.addConstructiveFeedback,
                minLines: 3,
                maxLines: 6,
              ),
            ),
            if (widget.maxGrade <= 0) ...[
              const SizedBox(height: 12),
              NexusStatusStrip(
                text: context.l10n.taskHasNoPoints,
                tone: NexusTone.amber,
                icon: Icons.info_outline_rounded,
              ),
            ],
            const SizedBox(height: 20),
            NexusButton(
              label: context.l10n.submitGrade,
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
    return own.isEmpty ? context.l10n.student : own;
  }

  Widget _gradeAttachmentTile(SubmissionAttachment attachment) {
    final icon = _iconForAttachment(
      attachment.fileType,
      attachment.fileName,
    );
    final name = attachment.fileName.isEmpty ? context.l10n.file : attachment.fileName;
    final size = nexusFileSize(attachment.fileSize);
    return NexusFileTile(
      name: name,
      icon: icon,
      caption: size,
      onTap: () => widget.onDownload(attachment),
      trailing: NexusSmallIconButton(
        icon: Icons.download_rounded,
        tooltip: context.l10n.downloadNamed(name),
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

/// Icon for an attachment, by mime type or file name. Top-level so both the
/// submission card and the grade sheet can use it. (The colour it used to
/// return was never drawn; chips are neutral.)
IconData _iconForAttachment(String fileType, String fileName) {
  final type = fileType.toLowerCase();
  final lower = fileName.toLowerCase();
  final name = lower.isEmpty ? type : lower;

  if (name.contains('.pdf') || type.contains('pdf')) {
    return Icons.picture_as_pdf_outlined;
  }
  if (name.contains('.zip') ||
      name.contains('.rar') ||
      name.contains('.7z') ||
      name.contains('compressed')) {
    return Icons.folder_zip_outlined;
  }
  if (name.contains('.png') ||
      name.contains('.jpg') ||
      name.contains('.jpeg') ||
      name.contains('.gif') ||
      name.contains('.webp') ||
      name.contains('.svg') ||
      type.contains('image')) {
    return Icons.image_outlined;
  }
  if (name.contains('.doc') ||
      type.contains('word') ||
      type.contains('msword')) {
    return Icons.description_outlined;
  }
  if (name.contains('.xls') ||
      name.contains('.csv') ||
      type.contains('excel') ||
      type.contains('spreadsheet')) {
    return Icons.table_chart_outlined;
  }
  if (name.contains('.ppt') ||
      type.contains('powerpoint') ||
      type.contains('presentation')) {
    return Icons.slideshow_outlined;
  }
  if (type.contains('audio') ||
      name.contains('.mp3') ||
      name.contains('.wav')) {
    return Icons.audiotrack_outlined;
  }
  if (type.contains('video') ||
      name.contains('.mp4') ||
      name.contains('.mov')) {
    return Icons.movie_outlined;
  }
  if (name.contains('.txt') ||
      name.contains('.md') ||
      type.contains('text')) {
    return Icons.article_outlined;
  }
  if (name.startsWith('http')) {
    return Icons.link_rounded;
  }
  return Icons.insert_drive_file_outlined;
}
