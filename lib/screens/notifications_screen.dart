import 'dart:async';

import 'package:flutter/material.dart';

import '../models/home_models.dart';
import '../navigation/announcement_navigation.dart';
import '../navigation/task_navigation.dart';
import '../services/home_service.dart';
import '../services/notifications_seen.dart';
import '../services/workspace_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../models/task_status.dart';
import '../utils/date_formatting.dart';
import '../utils/user_messages.dart';
import '../utils/text_direction.dart';

/// Activity feed opened from the bell icon (Home / Workspaces / Chats).
///
/// The backend has no notifications endpoint, so this page reuses the exact
/// data Home already loads (HomeService.fetchHomeData: the user's tasks with
/// deadlines and the workspaces' announcements) — no new API calls:
///  • "Due soon": tasks not finished yet, overdue or due in the next 7 days
///  • "Announcements": the latest announcements across workspaces
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.service, this.workspaceService});

  /// Defaults to [ApiHomeService].
  final HomeService? service;

  /// Defaults to [WorkspaceService].
  final WorkspaceService? workspaceService;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final HomeService _service = widget.service ?? ApiHomeService();
  late final WorkspaceService _workspaceService =
      widget.workspaceService ?? WorkspaceService();

  HomeData? _data;
  Object? _error;
  bool _loading = true;
  String? _openingId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = await _service.fetchHomeData();
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
        _loading = false;
      });
      // Everything shown now counts as seen: the bell's dot clears.
      unawaited(NotificationsSeen.markSeen(DateTime.now()));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _openDeadline(DeadlineItem deadline) async {
    if (_openingId != null) return;
    setState(() => _openingId = deadline.id);
    try {
      final target = await resolveTaskTarget(_workspaceService, deadline);
      if (!mounted) return;
      setState(() => _openingId = null);
      await openResolvedTask(context, target);
    } on TaskTargetException catch (e) {
      if (!mounted) return;
      setState(() => _openingId = null);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
    if (mounted) unawaited(_load());
  }

  Future<void> _openAnnouncement(Announcement announcement) async {
    if (_openingId != null) return; // ignore double taps
    setState(() => _openingId = announcement.id);
    await openAnnouncement(
      context,
      _workspaceService,
      announcement,
      onResolved: () => setState(() => _openingId = null),
    );
    // It may have been edited, pinned or deleted meanwhile.
    if (mounted) unawaited(_load());
  }

  /// Overdue and due-soon deadlines, by the same rule as Home's hero
  /// (TaskStage): overdue = past its deadline (no matter how long ago),
  /// due soon = within 7 days. This list used to drop anything overdue by
  /// more than 3 days, so Home said "1 overdue" while this said "0".
  List<DeadlineItem> _dueSoon(HomeData data) {
    final now = DateTime.now();
    return data.upcomingDeadlines
        .where((d) => !(d.task?.isDone ?? false))
        .where((d) {
          final stage = deadlineStage(d.dueDate, now: now);
          return stage == TaskStage.overdue || stage == TaskStage.dueSoon;
        })
        .toList()
      ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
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
            final data = _data;
            final dueSoon = data == null ? const <DeadlineItem>[] : _dueSoon(data);
            final announcements = data == null
                ? const <Announcement>[]
                : data.announcements.take(15).toList();

            return RefreshIndicator(
              color: p.primary,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                children: [
                  RiseIn(
                    offsetY: 8,
                    child: NexusTopRow(
                      title: context.l10n.notifications,
                      onBack: () => Navigator.pop(context),
                    ),
                  ),
                  const SizedBox(height: 22),
                  RiseIn(
                    delay: const Duration(milliseconds: 60),
                    child: NexusDisplayHeader(
                      title: context.l10n.activity,
                      subtitle: data == null
                          ? context.l10n.activityIntro
                          : context.l10n.dueSoonAndAnnouncements(
                              context.l10n.dueSoonTasksCount(dueSoon.length),
                              context.l10n.announcementsCount(
                                announcements.length,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.only(top: 60),
                      child: NexusLoader(),
                    )
                  else if (_error != null && data == null)
                    NexusErrorCard(
                      title: context.l10n.couldNotLoadNotifications,
                      message: _error is HomeServiceException
                          ? (_error as HomeServiceException).message
                          : userMessageFor(_error!),
                      onRetry: () {
                        setState(() => _loading = true);
                        unawaited(_load());
                      },
                    )
                  else if (dueSoon.isEmpty && announcements.isEmpty)
                    NexusEmptyCard(
                      icon: Icons.notifications_none_rounded,
                      tone: NexusTone.mint,
                      title: context.l10n.allCaughtUp,
                      text: context.l10n.notificationsEmpty,
                    )
                  else ...[
                    if (dueSoon.isNotEmpty) ...[
                      NexusSectionHeader(title: context.l10n.dueSoonSection),
                      const SizedBox(height: 10),
                      for (var i = 0; i < dueSoon.length; i++)
                        RiseIn(
                          delay: Duration(
                            milliseconds: (100 + i * 40).clamp(0, 400),
                          ),
                          offsetY: 8,
                          child: _FeedTile(
                            icon: dueSoon[i].dueDate.isBefore(DateTime.now())
                                ? Icons.error_outline_rounded
                                : Icons.event_note_rounded,
                            tone: dueSoon[i].dueDate.isBefore(DateTime.now())
                                ? NexusTone.danger
                                : dueSoon[i].isUrgent
                                    ? NexusTone.coral
                                    : NexusTone.amber,
                            title: dueSoon[i].title,
                            subtitle: [
                              if (dueSoon[i].workspaceName.isNotEmpty)
                                dueSoon[i].workspaceName,
                              formatTimeLeft(dueSoon[i].dueDate, context.l10n),
                              formatDeadlineDate(
                                dueSoon[i].dueDate,
                                context.l10n.localeName,
                              ),
                            ].join(' · '),
                            busy: _openingId == dueSoon[i].id,
                            onTap: dueSoon[i].canOpen
                                ? () => _openDeadline(dueSoon[i])
                                : null,
                          ),
                        ),
                      const SizedBox(height: 18),
                    ],
                    if (announcements.isNotEmpty) ...[
                      NexusSectionHeader(title: context.l10n.announcements),
                      const SizedBox(height: 10),
                      for (var i = 0; i < announcements.length; i++)
                        RiseIn(
                          delay: Duration(
                            milliseconds: (160 + i * 40).clamp(0, 480),
                          ),
                          offsetY: 8,
                          child: _FeedTile(
                            icon: Icons.campaign_outlined,
                            tone: NexusTone.maroon,
                            title: announcements[i].title,
                            subtitle:
                                '${announcements[i].category} · ${formatActivityTime(announcements[i].postedAt, context.l10n)}',
                            body: announcements[i].body.trim().isEmpty
                                ? null
                                : announcements[i].body.trim(),
                            busy: announcements[i].canOpen &&
                                _openingId == announcements[i].id,
                            onTap: announcements[i].canOpen
                                ? () => _openAnnouncement(announcements[i])
                                : null,
                          ),
                        ),
                    ],
                  ],
                ],
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _FeedTile extends StatelessWidget {
  const _FeedTile({
    required this.icon,
    required this.tone,
    required this.title,
    required this.subtitle,
    this.body,
    this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final NexusTone tone;
  final String title;
  final String subtitle;
  final String? body;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final c = nexusToneColors(tone, p);
    return Padding(
      padding: const EdgeInsets.only(bottom: NexusSpace.listGap),
      child: PressScale(
        pressedScale: onTap == null ? 1 : .97,
        child: GlassSurface(
          radius: 20,
          padding: EdgeInsets.zero,
          interactive: onTap != null,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(NexusRadius.lg),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NexusIconTile(
                      icon: icon,
                      background: c.bg,
                      foreground: c.fg,
                      size: 40,
                      radius: 13,
                      iconSize: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ContentText(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NexusText.strong(p),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NexusText.cap(p),
                          ),
                          if (body != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              body!,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.small(p),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (busy)
                      const Padding(
                        padding: EdgeInsetsDirectional.only(start: 8, top: 10),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else if (onTap != null)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 8, top: 10),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          color: p.ink3,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
