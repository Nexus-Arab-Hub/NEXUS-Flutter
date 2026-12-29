import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/workspace_model.dart';
import '../services/offline_api_cache.dart';
import '../services/workspace_service.dart';
import '../widgets/classroom_theme.dart';
import '../widgets/edit_workspace_sheet.dart';
import '../widgets/offline_badge.dart';
import '../widgets/workspace_cover_image.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../models/announcement_model.dart';
import '../navigation/direct_chat_navigation.dart';
import 'announcements_screen.dart';
import 'members_screen.dart';
import 'task_details_screen.dart';
import 'tasks_screen.dart';
import '../services/app_data_events.dart';
import '../l10n/l10n.dart';
import '../models/task_status.dart';
import '../utils/bounded_concurrency.dart';
import '../utils/date_formatting.dart';
import '../utils/text_direction.dart';

/// Result popped back to the workspace list.
class WorkspaceOverviewResult {
  final WorkspaceModel workspace;
  final bool deleted;
  final bool left;

  const WorkspaceOverviewResult({
    required this.workspace,
    this.deleted = false,
    this.left = false,
  });
}

/// One overview page for every role. Buttons change; the layout does not.
///
///   ADMIN      — created the workspace
///   MODERATOR  — admin promoted them
///   MEMBER     — joined with the 8-character code
///
/// Role comes from GET /workspaces/{id}/role — every user sees the page for
/// their own role (admin / moderator / member); there is no role switcher.
class WorkspaceOverviewScreen extends StatefulWidget {
  final WorkspaceModel workspace;
  final EditWorkspaceResult? initialEdit;

  /// Injected in tests; defaults to the real service (owned and disposed
  /// by this screen only when it created it).
  final WorkspaceService? service;

  const WorkspaceOverviewScreen({
    super.key,
    required this.workspace,
    this.initialEdit,
    this.service,
  });

  @override
  State<WorkspaceOverviewScreen> createState() =>
      _WorkspaceOverviewScreenState();
}

typedef _OverviewSnapshot = ({
  WorkspaceModel workspace,
  List<WorkspaceMember> people,
});

class _WorkspaceOverviewScreenState extends State<WorkspaceOverviewScreen> {
  late WorkspaceModel _workspace;
  late final WorkspaceService _service;
  int _section = 0;
  final Set<int> _visited = {0};
  String? _focusAnnouncementId;
  List<WorkspaceMember> _people = const [];

  /// Profile photos for the people preview, by user id (best effort).
  final Map<String, Uint8List> _photos = {};

  /// The band already shows the name, so the header title waits until the
  /// band has scrolled under the header (N7). Other sections always show it.
  final GlobalKey _heroKey = GlobalKey();
  final ValueNotifier<bool> _heroInView = ValueNotifier(true);
  List<AnnouncementModel> _latestAnnouncements = const [];
  bool _announcementsLoaded = false;
  bool _isRefreshing = true;
  bool _savingEdit = false;
  int _editRevision = 0;
  EditWorkspaceResult? _pendingEdit;
  String? _uploadedCoverId;
  String? _currentUserId;
  bool _attemptedCachePreview = false;
  DateTime? _savedAt;
  DateTime? _announcementsSavedAt;
  int _loadGeneration = 0;

  /// Only the owner may delete (backend checks owner_id, not the role).
  bool get _isOwner => _workspace.isOwnedBy(_currentUserId);

  /// Something this app changed (a task, an announcement, a member, the
  /// workspace) since the overview last loaded. Coming back from Tasks or
  /// Members reloads only then; it used to reload four requests every time.
  bool _changedSinceLoad = false;
  StreamSubscription<AppDataChange>? _changes;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? WorkspaceService();
    final workspace = widget.workspace;
    _workspace = _service.supportsCachePreview
        ? workspace.copyWith(
            myRole: WorkspaceRole.member,
            code: '',
            tasks: _visibleMemberTasks(workspace.tasks, saved: true),
          )
        : workspace;
    _changes = AppDataEvents.changes.listen((_) => _changedSinceLoad = true);
    _loadCurrentUserId();
    _loadFromApi();
    final initialEdit = widget.initialEdit;
    if (initialEdit != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_submitEdit(initialEdit));
      });
    }
  }

  Future<void> _loadCurrentUserId() async {
    final id = await _service.getCurrentUserId();
    if (!mounted) return;
    setState(() => _currentUserId = id);
  }

  @override
  void dispose() {
    _changes?.cancel();
    if (widget.service == null) _service.dispose();
    _heroInView.dispose();
    super.dispose();
  }

  void _reloadIfChanged() {
    if (!mounted) return;
    if (_gone) {
      // Found gone while another page was on top: close now.
      _popWith(left: true);
      return;
    }
    if (!_changedSinceLoad) return;
    _loadFromApi();
  }

  /// Single-flight load: at most one runs; asks arriving meanwhile
  /// (pull-to-refresh, coming back from Tasks or Members) collapse into ONE
  /// follow-up load, so an older answer can never land after a newer one.
  Future<void>? _loadInFlight;
  bool _reloadRequested = false;

  Future<void> _loadFromApi() {
    if (_gone) return Future.value();
    final running = _loadInFlight;
    if (running != null) {
      _reloadRequested = true;
      return running;
    }
    final run = _runLoad();
    _loadInFlight = run;
    return run;
  }

  Future<void> _runLoad() async {
    try {
      await _loadOnce();
    } finally {
      _loadInFlight = null;
      if (_reloadRequested && mounted) {
        _reloadRequested = false;
        unawaited(_loadFromApi());
      }
    }
  }

  Future<void> _loadOnce() async {
    _changedSinceLoad = false;
    final generation = ++_loadGeneration;
    final editRevision = _editRevision;
    final id = _workspace.id;
    var liveApplied = false;
    if (!_attemptedCachePreview && _service.supportsCachePreview) {
      _attemptedCachePreview = true;
      unawaited(() async {
        try {
          final preview = await OfflineApiCache.runCacheOnly(() async {
            final snapshot = OfflineApiCache.track(() => _readSnapshot(id))
              ..ignore();
            final announcements = _readAnnouncements(id);
            return (await snapshot, await announcements);
          });
          if (!mounted || generation != _loadGeneration || liveApplied || _gone) {
            return;
          }
          final (snapshot, announcements) = preview;
          if (snapshot.savedAt != null) {
            _applySnapshot(snapshot.value, snapshot.savedAt, editRevision);
            _applyAnnouncements(announcements.value, announcements.savedAt);
          }
        } catch (_) {
          // A first visit can have no saved workspace.
        }
      }());
    }

    final announcements = _readAnnouncements(id);
    try {
      final live = await OfflineApiCache.track(() => _readSnapshot(id));
      if (!mounted) return;
      liveApplied = true;
      unawaited(_loadFacePhotos(live.value.people));
      _applySnapshot(live.value, live.savedAt, editRevision, live: true);
      final latest = await announcements;
      if (!mounted) return;
      _applyAnnouncements(latest.value, latest.savedAt);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      if (_isAccessDenied(e)) {
        _closeAsGone();
        return;
      }
      setState(() => _isRefreshing = false);
      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isRefreshing = false);
    }
  }

  bool _isAccessDenied(Object error) =>
      error is WorkspaceServiceException &&
      (error.statusCode == 401 ||
          error.statusCode == 403 ||
          error.statusCode == 404);

  Future<WorkspaceRole> _readRole(String id) async {
    final role = await _service.getMyRole(id);
    // Remove staff access as soon as a downgrade arrives, even if the
    // workspace request fails or the optional requests are still pending.
    if (mounted && !OfflineApiCache.cacheOnly &&
        ((_isStaff && !role.isStaff) || (_isAdmin && !role.isAdmin))) {
      setState(() {
        _workspace = _workspace.copyWith(
          myRole: role,
          code: role.isStaff ? null : '',
          tasks: role.isStaff ? null : _visibleMemberTasks(_tasks, saved: true),
        );
      });
    }
    return role;
  }

  Future<({WorkspaceModel detailed, WorkspaceRole role, bool live})>
      _readIdentity(String id) async {
    final tracked = await OfflineApiCache.track(() async {
      try {
        return await (_service.getWorkspace(id), _readRole(id)).wait;
      } on ParallelWaitError<
          (WorkspaceModel?, WorkspaceRole?),
          (AsyncError?, AsyncError?)> catch (error) {
        final (detailsError, roleError) = error.errors;
        if (roleError != null && _isAccessDenied(roleError.error)) {
          Error.throwWithStackTrace(roleError.error, roleError.stackTrace);
        }
        final failure = (detailsError ?? roleError)!;
        Error.throwWithStackTrace(failure.error, failure.stackTrace);
      }
    });
    final savedAt = tracked.savedAt;
    if (savedAt != null) OfflineApiCache.noteServed(savedAt);
    final (detailed, role) = tracked.value;
    return (detailed: detailed, role: role, live: savedAt == null);
  }

  Future<_OverviewSnapshot> _readSnapshot(String id) async {
    final identityFuture = _readIdentity(id)..ignore();
    final tasksFuture = OfflineApiCache.track(
      () => _service.listAllTasks(id).then<List<WorkspaceTask>>(
        (tasks) => tasks,
        onError: (_) => const <WorkspaceTask>[],
      ),
    );
    final membersFuture = _service.listAllMembers(id).then<List<WorkspaceMember>?>(
      (members) => members,
      onError: (_) => null,
    );
    final identity = await identityFuture;
    final roleIsLive = !OfflineApiCache.cacheOnly && identity.live;
    final role = roleIsLive ? identity.role : WorkspaceRole.member;
    final tasksResult = await tasksFuture;
    final tasksSavedAt = tasksResult.savedAt;
    if (tasksSavedAt != null) OfflineApiCache.noteServed(tasksSavedAt);
    var tasks = tasksResult.value;
    if (!role.isStaff) {
      // A previous staff response can contain drafts. Cached membership
      // cannot grant access to those tasks or to staff controls.
      tasks = _visibleMemberTasks(tasks, saved: tasksSavedAt != null);
      if (mounted && tasks.isNotEmpty) {
        tasks = await _hydrateSubmissionStates(tasks);
      }
    }

    final members = await membersFuture;
    var people = members ?? const <WorkspaceMember>[];
    if (members != null && roleIsLive && mounted) {
      try {
        people = await _withNames(members);
      } catch (_) {
        // The list and count are still available without the names.
      }
    }
    return (
      workspace: identity.detailed.copyWith(
        myRole: role,
        code: role.isStaff ? null : '',
        tasks: tasks,
        studentsCount: members?.length,
      ),
      people: people,
    );
  }

  List<WorkspaceTask> _visibleMemberTasks(
    List<WorkspaceTask> tasks, {
    required bool saved,
  }) =>
      tasks.where((task) => task.visibleToMember(saved: saved)).toList();

  Future<({List<AnnouncementModel> value, DateTime? savedAt})>
      _readAnnouncements(String id) => OfflineApiCache.track(() async {
        try {
          final page = await _service.listAnnouncements(id, pageSize: 5);
          return page.announcements;
        } catch (_) {
          return const <AnnouncementModel>[];
        }
      });

  void _applyAnnouncements(
    List<AnnouncementModel> announcements,
    DateTime? savedAt,
  ) {
    setState(() {
      _latestAnnouncements = announcements;
      _announcementsLoaded = true;
      _announcementsSavedAt = savedAt;
    });
  }

  void _applySnapshot(
    _OverviewSnapshot snapshot,
    DateTime? savedAt,
    int editRevision, {
    bool live = false,
  }) {
    final editedSinceLoad = editRevision != _editRevision;
    setState(() {
      _workspace = snapshot.workspace.copyWith(
        title: editedSinceLoad ? _workspace.title : null,
        description: editedSinceLoad ? _workspace.description : null,
        imageUrl: editedSinceLoad ? _workspace.imageUrl : null,
        status: editedSinceLoad ? _workspace.status : null,
      );
      _people = snapshot.people;
      _savedAt = savedAt;
      if (live) {
        _isRefreshing = false;
        _announcementsSavedAt = null;
      }
    });
  }

  bool _gone = false;

  /// This user can no longer open the workspace: say so, let Home and the
  /// Workspaces tab drop it, and close the page (once it is on top again,
  /// if a page was opened over it).
  void _closeAsGone() {
    if (_gone) return;
    _gone = true;
    AppDataEvents.notify(AppDataChange.workspaces);
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.noLongerInWorkspace)));
    if (ModalRoute.of(context)?.isCurrent ?? true) {
      _popWith(left: true);
    }
  }

  /// Names for the people preview. Everyone missing from the member list
  /// is asked for in ONE batch request (the Members tab does the same), so
  /// the faces show real initials rather than a placeholder. Staff, shown
  /// by name, fall back to a single lookup if the batch had no answer.
  Future<List<WorkspaceMember>> _withNames(
    List<WorkspaceMember> members,
  ) async {
    final me = _currentUserId ?? await _service.getCurrentUserId();
    final missing = [
      for (final m in members)
        if (m.name.trim().isEmpty) m.userId,
    ];
    var names = const <String, String>{};
    if (missing.isNotEmpty) {
      try {
        names = await _service.getUserNamesBatch(missing);
      } catch (_) {}
    }
    return Future.wait(members.map((m) async {
      var name = m.name.trim();
      if (name.isEmpty) name = (names[m.userId.trim()] ?? '').trim();
      if (name.isEmpty && m.role.isStaff) {
        try {
          name = (await _service.getUserPublicInfo(m.userId)).name ?? '';
        } catch (_) {}
      }
      return m.copyWith(name: name, isYou: me != null && me == m.userId);
    }));
  }

  /// Photos for the faces the preview actually shows: up to three staff
  /// rows and five student faces.
  Future<void> _loadFacePhotos(List<WorkspaceMember> people) async {
    final staff = people.where((m) => m.role.isStaff).take(3);
    final students = people.where((m) => !m.role.isStaff).take(5);
    final ids = {
      for (final m in [...staff, ...students])
        if (m.userId.trim().isNotEmpty && !_photos.containsKey(m.userId))
          m.userId,
    };
    var changed = false;
    await mapWithConcurrency(ids.toList(), (String id) async {
      try {
        final bytes = await _service.fetchUserAvatarBytes(id);
        if (bytes == null || bytes.isEmpty) return;
        _photos[id] = bytes;
        changed = true;
      } catch (_) {}
    });
    if (changed && mounted) setState(() {});
  }

  /// A face for [m]: their photo, their initials, or (no name known) a
  /// person glyph, never a placeholder word turned into initials.
  Widget _face(NexusPalette p, WorkspaceMember m, {double size = 40}) {
    final photo = _photos[m.userId];
    final name = m.name.trim();
    final tone = m.isYou ? NexusTone.maroon : nexusToneFor(m.userId);
    return NexusPersonAvatar(
      initials: nexusInitials(name),
      tone: tone,
      size: size,
      image: photo != null
          ? Image.memory(photo, fit: BoxFit.cover)
          : name.isEmpty
          ? ColoredBox(
              color: nexusToneColors(tone, p).bg,
              child: Icon(
                Icons.person_rounded,
                size: size * .55,
                color: nexusToneColors(tone, p).fg,
              ),
            )
          : null,
    );
  }

  /// Parallel, best-effort hydration of each task's submission state.
  /// Only delivered tasks are queried (drafts are staff-only anyway) and
  /// tasks that already carry a submission status are skipped.
  Future<List<WorkspaceTask>> _hydrateSubmissionStates(
    List<WorkspaceTask> tasks,
  ) async {
    // A few at a time: a workspace with many tasks used to fire one
    // request per task in the same instant.
    final results = await mapWithConcurrency(tasks, (WorkspaceTask task) async {
      if (task.id.isEmpty || !task.isDelivered) return task;
      if (task.submissionStatus.trim().isNotEmpty || task.submitted) {
        return task; // list already told us — skip the extra call
      }
      try {
        final mine = await _service.getMySubmission(task.id);
        if (!mounted || mine == null) return task;
        return task.copyWith(
          submitted: mine.isSubmitted || mine.isGraded || mine.isReturned,
          submissionStatus: mine.status,
        );
      } catch (_) {
        return task; // best effort — the counter just stays at "to do"
      }
    });
    return results;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  WorkspaceRole get _role => _workspace.myRole;

  bool get _isAdmin => !_gone && _role.isAdmin;

  bool get _isStaff => _role.isStaff;

  /// Prefer GET /workspaces/{id}/tasks (`tasks`). Fall back to local JSON
  /// `assignments` / `quizzes` until the API is wired.
  List<WorkspaceTask> get _tasks => _workspace.tasks;

  int get _leftStatCount {
    if (_tasks.isNotEmpty) {
      return _tasks.where((task) => !task.isDone).length;
    }

    final openAssignments =
        _workspace.assignments.where((a) => !a.submitted).length;
    final openQuizzes =
        _workspace.quizzes.where((q) => !q.completed).length;
    return openAssignments + openQuizzes;
  }

  void _popWith({bool deleted = false, bool left = false}) {
    Navigator.pop(
      context,
      WorkspaceOverviewResult(
        workspace: _workspace,
        deleted: deleted,
        left: left,
      ),
    );
  }

  Future<void> _openEdit() async {
    if (!_isAdmin || _savingEdit) return;

    final result = await showModalBottomSheet<EditWorkspaceResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (context) => EditWorkspaceSheet(workspace: _workspace),
    );

    if (result == null || !mounted || !_isAdmin) return;
    await _submitEdit(result);
  }

  Future<void> _submitEdit(EditWorkspaceResult result) async {
    if (_gone || _savingEdit) return;
    if (!identical(_pendingEdit, result)) {
      _pendingEdit = result;
      _uploadedCoverId = null;
    }
    setState(() => _savingEdit = true);
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final l10n = context.l10n;
    try {
      final cover = result.coverFile;
      if (cover != null && _uploadedCoverId == null) {
        final mime = cover.mimeType ?? WorkspaceService.mimeFor(cover.name, null);
        if (!mime.startsWith('image/') ||
            !WorkspaceService.allowedWorkspaceMimeTypes.contains(mime)) {
          throw WorkspaceServiceException(l10n.coverImageTypes);
        }
        if (await cover.length() > 50 * 1024 * 1024) {
          throw WorkspaceServiceException(l10n.coverImageTooLarge);
        }
        final uploaded = await _service.uploadWorkspaceAsset(
          workspaceId: _workspace.id,
          fileName: cover.name,
          mimeType: mime,
          bytes: await cover.readAsBytes(),
        );
        _uploadedCoverId = uploaded.assetId;
      }

      await _service.updateWorkspace(
        id: _workspace.id,
        name: result.name,
        description: result.description,
        coverImageId: _uploadedCoverId,
      );
      if (!mounted) return;
      setState(() {
        _editRevision++;
        _workspace = _workspace.copyWith(
          title: result.name,
          description: result.description,
          imageUrl: _uploadedCoverId,
        );
        _pendingEdit = null;
        _uploadedCoverId = null;
      });
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(error is WorkspaceServiceException
            ? error.message
            : context.l10n.couldNotSaveTheWorkspaceChanges),
        action: SnackBarAction(
          label: context.l10n.retry,
          onPressed: () {
            if (mounted && _isAdmin && identical(_pendingEdit, result)) {
              unawaited(_submitEdit(result));
            }
          },
        ),
      ));
    } finally {
      if (mounted) setState(() => _savingEdit = false);
    }
  }

  Future<void> _confirmArchive() async {
    if (!_isAdmin) return;
    final archived = _workspace.status == TaskStatus.archived;
    final ok = await _confirm(
      title: archived ? context.l10n.restoreWorkspace : context.l10n.archiveWorkspace,
      body: archived
          ? context.l10n.restoreThisWorkspaceSoMembersCan
          : context.l10n.archivedWorkspacesAreHiddenFromThe,
      confirmLabel: archived ? context.l10n.restore : context.l10n.archive,
      icon: archived ? Icons.unarchive_outlined : Icons.archive_outlined,
    );
    if (ok != true || !mounted || !_isAdmin) return;

    try {
      if (archived) {
        await _service.restoreWorkspace(_workspace.id);
      } else {
        await _service.archiveWorkspace(_workspace.id);
      }

      if (!mounted) return;

      setState(() {
        _editRevision++;
        _workspace = _workspace.copyWith(
          status: archived ? TaskStatus.active : TaskStatus.archived,
        );
      });
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<void> _confirmDelete() async {
    if (!_isAdmin || !_isOwner) return;
    final ok = await _confirm(
      title: context.l10n.deleteWorkspace,
      body:
          context.l10n.thisPermanentlyDeletesTheWorkspaceMembers,
      confirmLabel: context.l10n.delete,
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (ok != true || !mounted || !_isAdmin || !_isOwner) return;

    try {
      await _service.deleteWorkspace(_workspace.id);
      if (!mounted) return;
      _popWith(deleted: true);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<void> _confirmLeave() async {
    final ok = await _confirm(
      title: context.l10n.leaveWorkspace2,
      body: _isAdmin
          ? context.l10n.ifYouAreTheLastAdmin
          : context.l10n.leaveWorkspaceMember,
      confirmLabel: context.l10n.leave,
      destructive: true,
      icon: Icons.logout_rounded,
    );
    if (ok != true || !mounted) return;

    try {
      await _service.leaveWorkspace(_workspace.id);
      if (!mounted) return;
      _popWith(left: true);
    } on WorkspaceServiceException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  Future<bool?> _confirm({
    required String title,
    required String body,
    required String confirmLabel,
    bool destructive = false,
    IconData icon = Icons.warning_amber_rounded,
  }) {
    return showNexusConfirmDialog(
      context,
      title: title,
      message: body,
      confirmLabel: confirmLabel,
      icon: icon,
      danger: destructive,
    );
  }

  // ==================== ACTIONS SHEET ====================

  Future<void> _openActions() async {
    final archived = _workspace.status == TaskStatus.archived;
    final action = await showModalBottomSheet<_OverviewMenu>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (sheetContext) => NexusSheetFrame(
        child: Builder(builder: (context) {
          final p = NexusScope.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ContentText(
                          _workspace.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.titleL(p),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          context.l10n.workspaceActions,
                          style: NexusText.labelM(p),
                        ),
                      ],
                    ),
                  ),
                  NexusCloseButton(
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_isAdmin) ...[
                _actionRow(
                  sheetContext,
                  value: _OverviewMenu.edit,
                  icon: Icons.edit_outlined,
                  tone: NexusTone.neutral,
                  title: context.l10n.editWorkspace,
                  subtitle: context.l10n.nameDescriptionAndCover,
                ),
                const SizedBox(height: 8),
                _actionRow(
                  sheetContext,
                  value: _OverviewMenu.archive,
                  icon: archived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                  tone: NexusTone.amber,
                  title: archived ? context.l10n.restoreWorkspace2 : context.l10n.archiveWorkspace2,
                  subtitle: archived
                      ? context.l10n.showItInTheActiveList
                      : context.l10n.hiddenFromActiveRestoreItAny,
                ),
                const SizedBox(height: 8),
              ],
              _actionRow(
                sheetContext,
                value: _OverviewMenu.leave,
                icon: Icons.logout_rounded,
                tone: NexusTone.neutral,
                title: context.l10n.leaveWorkspace,
                subtitle: context.l10n.rejoinLaterWithTheInviteCode,
              ),
              if (_isOwner && _isAdmin) ...[
                const SizedBox(height: 8),
                _actionRow(
                  sheetContext,
                  value: _OverviewMenu.delete,
                  icon: Icons.delete_outline_rounded,
                  tone: NexusTone.danger,
                  title: context.l10n.deleteWorkspace2,
                  subtitle: context.l10n.removesMembersTasksAndAnnouncements,
                  danger: true,
                ),
              ],
            ],
          );
        }),
      ),
    );

    if (!mounted || action == null) return;
    switch (action) {
      case _OverviewMenu.edit:
        await _openEdit();
      case _OverviewMenu.archive:
        await _confirmArchive();
      case _OverviewMenu.delete:
        await _confirmDelete();
      case _OverviewMenu.leave:
        await _confirmLeave();
    }
  }

  Widget _actionRow(
    BuildContext sheetContext, {
    required _OverviewMenu value,
    required IconData icon,
    required NexusTone tone,
    required String title,
    required String subtitle,
    bool danger = false,
  }) {
    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final tile = nexusToneColors(tone, p);
      return PressScale(
        pressedScale: .97,
        child: Container(
          decoration: BoxDecoration(
            color: p.glassTop,
            borderRadius: BorderRadius.circular(NexusRadius.lg),
            border: Border.all(color: p.glassBorder),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(NexusRadius.lg),
              onTap: () => Navigator.pop(sheetContext, value),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    NexusIconTile(
                      icon: icon,
                      background: tile.bg,
                      foreground: tile.fg,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ContentText(
                            title,
                            style: NexusText.titleS(p).copyWith(
                              color: danger ? p.danger : p.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(subtitle, style: NexusText.labelM(p)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  // ==================== BUILD ====================

  /// The four sections of a workspace, always visible under the top bar
  /// (W1): one place for the course instead of a hub of separate pages.
  static const int _overview = 0;
  static const int _tasksSection = 1;
  static const int _announcementsSection = 2;
  static const int _membersSection = 3;

  void _goTo(int section) {
    if (section == _section) return;
    setState(() {
      _section = section;
      _visited.add(section);
    });
    // Back on Overview: follow anything changed in another section.
    if (section == _overview) _reloadIfChanged();
  }

  void _openAnnouncement(AnnouncementModel a) {
    setState(() => _focusAnnouncementId = a.id);
    _goTo(_announcementsSection);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<WorkspaceOverviewResult>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // System back inside a section returns to Overview first.
        if (_section != _overview) {
          _goTo(_overview);
        } else {
          _popWith();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: NexusBackdrop(
          child: SafeArea(
            bottom: false,
            child: Builder(builder: (context) {
              final p = NexusScope.of(context);
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: _buildTopBar(p),
                  ),
                  _buildSectionBar(p),
                  SizedBox(
                    height: 2,
                    child: _isRefreshing || _savingEdit
                        ? LinearProgressIndicator(
                            minHeight: 2,
                            color: p.accent,
                            backgroundColor: Colors.transparent,
                          )
                        : null,
                  ),
                  Expanded(
                    child: IndexedStack(
                      index: _section,
                      children: [
                        _buildOverview(p),
                        // Sections are built the first time they are
                        // opened, then kept (scroll and filters survive
                        // switching).
                        _visited.contains(_tasksSection)
                            ? TasksScreen(
                                key: ValueKey('ws-tasks-${_role.name}'),
                                workspace: _workspace,
                                embedded: true,
                              )
                            : const SizedBox.shrink(),
                        _visited.contains(_announcementsSection)
                            ? AnnouncementsScreen(
                                key: ValueKey(
                                  'ws-announcements-${_role.name}-'
                                  '${_focusAnnouncementId ?? ''}',
                                ),
                                workspaceId: _workspace.id,
                                role: _role,
                                workspaceTitle: _workspace.title,
                                focusAnnouncementId: _focusAnnouncementId,
                                embedded: true,
                              )
                            : const SizedBox.shrink(),
                        _visited.contains(_membersSection)
                            ? MembersScreen(
                                key: ValueKey('ws-members-${_role.name}'),
                                workspace: _workspace,
                                embedded: true,
                              )
                            : const SizedBox.shrink(),
                      ],
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(NexusPalette p) {
    return Row(
      children: [
        NexusBackButton(onPressed: () => _popWith()),
        const SizedBox(width: 12),
        Expanded(
          child: ValueListenableBuilder<bool>(
            valueListenable: _heroInView,
            builder: (context, heroInView, title) => AnimatedOpacity(
              key: const ValueKey('ws-topbar-title'),
              opacity: _section == _overview && heroInView ? 0 : 1,
              duration: const Duration(milliseconds: 180),
              // Screen readers still hear the name in the header.
              alwaysIncludeSemantics: true,
              child: title,
            ),
            child: ContentText(
              _workspace.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NexusText.title(p),
            ),
          ),
        ),
        const SizedBox(width: 8),
        // One More menu for every role (W4): Leave is no longer a bare
        // icon next to Back.
        GlassIconButton(
          icon: const Icon(Icons.more_horiz_rounded),
          tooltip: context.l10n.moreActions,
          onPressed: _openActions,
        ),
      ],
    );
  }

  Widget _buildSectionBar(NexusPalette p) {
    final l10n = context.l10n;
    final todo = _isStaff ? 0 : _leftStatCount;
    final items = <(IconData, IconData, String, int)>[
      (Icons.space_dashboard_outlined, Icons.space_dashboard_rounded,
          l10n.sectionOverview, 0),
      (Icons.assignment_outlined, Icons.assignment_rounded, l10n.tasks, todo),
      (Icons.campaign_outlined, Icons.campaign_rounded, l10n.announcements, 0),
      (Icons.group_outlined, Icons.group_rounded, l10n.members, 0),
    ];
    return Semantics(
      container: true,
      label: l10n.workspaceSections,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.glassBorder)),
        ),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: _sectionTab(
                  p,
                  index: i,
                  icon: items[i].$1,
                  selectedIcon: items[i].$2,
                  label: items[i].$3,
                  count: items[i].$4,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTab(
    NexusPalette p, {
    required int index,
    required IconData icon,
    required IconData selectedIcon,
    required String label,
    required int count,
  }) {
    final selected = _section == index;
    final color = selected ? (p.isDark ? p.accent : p.primary) : p.ink2;
    return Semantics(
      button: true,
      selected: selected,
      label: count > 0 ? '$label, $count' : label,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('ws-section-$index'),
        onTap: () => _goTo(index),
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected
                    ? (p.isDark ? p.accent : p.primary)
                    : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(selected ? selectedIcon : icon, size: 22, color: color),
                  if (count > 0)
                    PositionedDirectional(
                      top: -4,
                      end: -12,
                      child: Container(
                        constraints:
                            const BoxConstraints(minWidth: 18, minHeight: 18),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.primary,
                          borderRadius: BorderRadius.circular(NexusRadius.full),
                        ),
                        child: Text(
                          '$count',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: NexusText.labelM(p).copyWith(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? p.ink : p.ink2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverview(NexusPalette p) {
    final announcementsSavedAt = _announcementsSavedAt;
    var savedAt = _savedAt;
    if (announcementsSavedAt != null &&
        (savedAt == null || announcementsSavedAt.isBefore(savedAt))) {
      savedAt = announcementsSavedAt;
    }
    return RefreshIndicator(
      color: p.accent,
      onRefresh: _loadFromApi,
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.depth == 0) {
            final band = _heroKey.currentContext?.size?.height ?? 96;
            // 16 = the list's top padding above the band.
            _heroInView.value = n.metrics.pixels < band + 16 - 24;
          }
          return false;
        },
        child: ListView(
        key: const PageStorageKey('ws-overview'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          if (savedAt != null && !_isRefreshing)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OfflineBadge(savedAt: savedAt, onRetry: _loadFromApi),
            ),
          KeyedSubtree(key: _heroKey, child: _buildHero(p)),
          if (_pendingEdit != null && !_savingEdit && _isAdmin)
            TextButton.icon(
              onPressed: () => _submitEdit(_pendingEdit!),
              icon: const Icon(Icons.refresh_rounded),
              label: Text(context.l10n.retrySavingWorkspaceChanges),
            ),
          const SizedBox(height: 28),
          // 1. The work: next tasks, one tap each.
          _buildNextUp(p),
          const SizedBox(height: 28),
          // 2. What the instructors said (W2).
          _buildAnnouncementsPreview(p),
          const SizedBox(height: 28),
          // 3. Who is in the class (W3).
          _buildPeople(p),
        ],
      ),
      ),
    );
  }

  // ==================== HERO ====================

  Widget _buildHero(NexusPalette p) {
    // Repaint once this classroom's saved colour is known.
    return ValueListenableBuilder<int>(
      valueListenable: ClassroomColors.version,
      builder: (context, _, _) => _buildHeroContent(p),
    );
  }

  /// The class's tinted band carries its identity: name, course line and
  /// the full description sit inside it. With a cover photo, a dark scrim
  /// keeps the text readable on any image.
  Widget _buildHeroContent(NexusPalette p) {
    final tint = workspaceTintFor(_workspace);
    final badge = _workspace.badge.text.trim();
    final subline = [
      _workspace.department.trim(),
      _workspace.instructor.name.trim(),
    ].where((s) => s.isNotEmpty).join(' · ');
    final code = _workspace.code.trim();
    final description = _workspace.description.trim();
    final hasCover = _workspace.imageUrl.trim().isNotEmpty;
    final ink = hasCover ? Colors.white : tint.ink(p);
    final softInk = hasCover
        ? Colors.white.withValues(alpha: .88)
        : tint.ink(p).withValues(alpha: .84);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          key: const ValueKey('overview-hero-band'),
          borderRadius: BorderRadius.circular(NexusRadius.lg),
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: tint.fill(p))),
              if (hasCover) ...[
                Positioned.fill(
                  child: WorkspaceCoverImage(
                    workspace: _workspace,
                    fallback: const SizedBox.shrink(),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: .35),
                          Colors.black.withValues(alpha: .70),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              ConstrainedBox(
                // Hugs its text: equal padding on every side, whether or not
                // there is a course line or description.
                constraints: const BoxConstraints(minWidth: double.infinity),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: ContentText(
                          _workspace.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.headline(p).copyWith(color: ink),
                        ),
                      ),
                      if (subline.isNotEmpty) ...[
                        const SizedBox(height: NexusSpace.xs),
                        Text(
                          subline,
                          style: NexusText.labelM(p).copyWith(color: softInk),
                        ),
                      ],
                      if (description.isNotEmpty) ...[
                        const SizedBox(height: NexusSpace.md),
                        ContentText(
                          description,
                          style: NexusText.bodyM(p).copyWith(color: softInk),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (badge.isNotEmpty ||
            _workspace.status == TaskStatus.archived ||
            (_isStaff && code.isNotEmpty)) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (badge.isNotEmpty)
                NexusToneChip(label: badge, tone: NexusTone.neutral),
              if (_workspace.status == TaskStatus.archived)
                NexusToneChip(
                  label: context.l10n.archived,
                  tone: NexusTone.amber,
                ),
              if (_isStaff && code.isNotEmpty)
                ActionChip(
                  key: const ValueKey('ws-copy-code'),
                  avatar: Icon(Icons.copy_rounded, size: 16, color: p.ink2),
                  label: Text('${context.l10n.inviteCode}: $code'),
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                  backgroundColor: p.glassTop,
                  side: BorderSide(color: p.glassBorder),
                  shape: const StadiumBorder(),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    _showMessage(context.l10n.joinCodeCopied);
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }

  // ==================== ANNOUNCEMENTS PREVIEW ====================

  Widget _buildAnnouncementsPreview(NexusPalette p) {
    final l10n = context.l10n;
    final list = [..._latestAnnouncements]..sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        final ad = a.createdAt, bd = b.createdAt;
        if (ad == null || bd == null) return 0;
        return bd.compareTo(ad);
      });
    final shown = list.take(2).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NexusSectionHeader(
          title: l10n.announcements,
          actionLabel: l10n.seeAll,
          onAction: () => _goTo(_announcementsSection),
        ),
        const SizedBox(height: 8),
        if (!_announcementsLoaded)
          const SizedBox(height: 72, child: Center(child: NexusLoader()))
        else if (shown.isEmpty)
          GlassSurface(
            shadow: false,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.campaign_outlined, size: 20, color: p.ink3),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _isStaff
                        ? l10n.noAnnouncementsHereStaff
                        : l10n.noAnnouncementsHere,
                    style: NexusText.body(p),
                  ),
                ),
              ],
            ),
          )
        else
          NexusListGroup(
            dividerInset: 16,
            children: [for (final a in shown) _announcementRow(p, a)],
          ),
      ],
    );
  }

  Widget _announcementRow(NexusPalette p, AnnouncementModel a) {
    final l10n = context.l10n;
    final when = a.createdAt == null
        ? ''
        : formatActivityTime(a.createdAt!.toLocal(), l10n);
    final author = a.createdByName.trim();
    final meta = [author, when].where((s) => s.isNotEmpty).join(' · ');
    return KeyedSubtree(
      key: ValueKey('ws-announcement-${a.id}'),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => _openAnnouncement(a),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 12, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (a.isPinned) ...[
                        Row(
                          children: [
                            Icon(Icons.push_pin_rounded,
                                size: 14, color: p.accent),
                            const SizedBox(width: 4),
                            Text(
                              l10n.pinned,
                              style: NexusText.small(p).copyWith(
                                color: p.accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                      ],
                      if (a.title.trim().isNotEmpty)
                        Text(
                          a.title.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.strong(p),
                        ),
                      if (a.content.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          a.content.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.body(p),
                        ),
                      ],
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(meta, style: NexusText.small(p)),
                      ],
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: p.ink3, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==================== PEOPLE ====================

  Widget _buildPeople(NexusPalette p) {
    final l10n = context.l10n;
    final staff = _people.where((m) => m.role.isStaff).toList();
    final students = _people.where((m) => !m.role.isStaff).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NexusSectionHeader(
          title: l10n.peopleSection,
          actionLabel: l10n.seeEveryone,
          onAction: () => _goTo(_membersSection),
        ),
        const SizedBox(height: 8),
        GlassSurface(
          padding: EdgeInsets.zero,
          shadow: false,
          child: Column(
            children: [
              for (final m in staff.take(3)) _staffRow(p, m),
              if (staff.isNotEmpty) Divider(height: 1, color: p.glassBorder),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const ValueKey('ws-people-students'),
                  onTap: () => _goTo(_membersSection),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12),
                    child: Row(
                      children: [
                        _faces(p, students),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            l10n.studentsCount(students.length),
                            style: NexusText.strong(p),
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded,
                            color: p.ink3, size: 22),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _staffRow(NexusPalette p, WorkspaceMember m) {
    final l10n = context.l10n;
    final name = m.displayName.trim().isEmpty ? l10n.member : m.displayName;
    final role = m.role.isAdmin ? l10n.admin : l10n.moderator;
    return Padding(
      key: ValueKey('ws-staff-${m.userId}'),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 6, 10),
      child: Row(
        children: [
          _face(p, m),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.isYou ? '$name (${l10n.you})' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NexusText.strong(p),
                ),
                Text(role, style: NexusText.small(p)),
              ],
            ),
          ),
          if (!m.isYou && m.userId.trim().isNotEmpty)
            IconButton(
              tooltip: l10n.messagePerson(name),
              icon: Icon(Icons.chat_bubble_outline_rounded, color: p.accent),
              onPressed: () =>
                  openDirectChat(context, userId: m.userId, name: name),
            ),
        ],
      ),
    );
  }

  /// Up to five overlapping initials circles, then "+n".
  Widget _faces(NexusPalette p, List<WorkspaceMember> students) {
    const size = 32.0;
    const step = 22.0;
    final shown = students.take(5).toList();
    final extra = students.length - shown.length;
    final count = shown.length + (extra > 0 ? 1 : 0);
    if (count == 0) {
      return Icon(Icons.group_outlined, size: 24, color: p.ink3);
    }
    return SizedBox(
      width: size + step * (count - 1),
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            PositionedDirectional(
              start: step * i,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: p.glassTop, width: 2),
                ),
                child: _face(p, shown[i], size: size - 4),
              ),
            ),
          if (extra > 0)
            PositionedDirectional(
              start: step * shown.length,
              child: Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.inputFill,
                  border: Border.all(color: p.glassTop, width: 2),
                ),
                child: Text(
                  context.l10n.andMoreStudents(extra),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.ink2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ==================== UP NEXT ====================

  /// Members: the tasks still to hand in, soonest first (overdue on top).
  /// Staff: published tasks still open. At most three; "All tasks" opens
  /// the full list.
  List<WorkspaceTask> get _nextUpTasks {
    final now = DateTime.now();
    final open = _tasks.where((t) {
      final stage = taskStage(t, manager: _isStaff, now: now);
      return _isStaff
          ? stage == TaskStage.published
          : stage == TaskStage.todo ||
              stage == TaskStage.dueSoon ||
              stage == TaskStage.overdue;
    }).toList()
      ..sort((a, b) {
        final ad = a.deadline, bd = b.deadline;
        if (ad == null && bd == null) return 0;
        if (ad == null) return 1;
        if (bd == null) return -1;
        return ad.compareTo(bd);
      });
    return open.take(3).toList();
  }

  Future<void> _openTask(WorkspaceTask task) async {
    await Navigator.push(
      context,
      nexusPushRoute((context) => TaskDetailsScreen(
            workspace: _workspace,
            task: task,
            isStaff: _isStaff,
          )),
    );
    _reloadIfChanged();
  }

  Widget _buildNextUp(NexusPalette p) {
    final l10n = context.l10n;
    final tasks = _nextUpTasks;
    final now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NexusSectionHeader(
          title: _isStaff ? l10n.openTasksSection : l10n.upNext,
          actionLabel: l10n.tabAllTasks,
          onAction: () => _goTo(_tasksSection),
        ),
        const SizedBox(height: 8),
        if (tasks.isEmpty)
          GlassSurface(
            shadow: false,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.check_circle_outline_rounded,
                    size: 20, color: p.success),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _isRefreshing && _tasks.isEmpty
                        ? '…'
                        : (_isStaff
                            ? l10n.noOpenTasksStaff
                            : l10n.nothingDueHere),
                    style: NexusText.body(p),
                  ),
                ),
              ],
            ),
          )
        else
          NexusListGroup(
            // Where the row's text starts: 16 padding, 52 stamp, 12 gap.
            dividerInset: 80,
            children: [for (final task in tasks) _nextUpRow(p, task, now)],
          ),
      ],
    );
  }

  Widget _nextUpRow(NexusPalette p, WorkspaceTask task, DateTime now) {
    final l10n = context.l10n;
    final deadline = task.deadline?.toLocal();
    final overdue = deadline != null && deadline.isBefore(now) && !_isStaff;
    final soon = deadline != null &&
        !overdue &&
        deadline.difference(now) < const Duration(hours: 48);
    final meta = deadline == null
        ? ''
        : '${formatTimeLeft(deadline, l10n, now: now)} · '
            '${formatDeadlineDate(deadline, l10n.localeName, now: now)}';
    return KeyedSubtree(
      key: ValueKey('overview-task-${task.id}'),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => _openTask(task),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12),
            child: Row(
              children: [
                // The date stamp, coloured by urgency only: red overdue,
                // amber within 48 h. No date: a plain task tile.
                if (deadline != null)
                  NexusDateStamp(
                    date: deadline,
                    now: now,
                    tone: overdue
                        ? NexusTone.danger
                        : soon
                            ? NexusTone.amber
                            : NexusTone.neutral,
                  )
                else
                  NexusIconTile(
                    icon: Icons.assignment_outlined,
                    background: p.inputFill,
                    foreground: p.ink2,
                    size: 52,
                    radius: 12,
                    iconSize: 22,
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.title.isEmpty ? l10n.task : task.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NexusText.strong(p),
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.small(p).copyWith(
                            color: overdue ? p.danger : null,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: p.ink3, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _OverviewMenu { edit, archive, delete, leave }


