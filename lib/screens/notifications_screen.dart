import 'dart:async';

import 'package:flutter/material.dart';

import '../models/home_models.dart';
import '../navigation/task_navigation.dart';
import '../services/home_service.dart';
import '../services/workspace_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';

/// Activity feed opened from the bell icon (Home / Workspaces / Chats).
///
/// The backend has no notifications endpoint, so this page reuses the exact
/// data Home already loads (HomeService.fetchHomeData: the user's tasks with
/// deadlines and the workspaces' announcements) — no new API calls:
///  • "Due soon": tasks not finished yet, overdue or due in the next 7 days
///  • "Announcements": the latest announcements across workspaces
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.service});

  /// Defaults to [ApiHomeService].
  final HomeService? service;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final HomeService _service = widget.service ?? ApiHomeService();
  final WorkspaceService _workspaceService = WorkspaceService();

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

  List<DeadlineItem> _dueSoon(HomeData data) {
    final now = DateTime.now();
    final from = now.subtract(const Duration(days: 3));
    final to = now.add(const Duration(days: 7));
    return data.upcomingDeadlines
        .where((d) =>
            !(d.task?.isDone ?? false) &&
            d.dueDate.isAfter(from) &&
            d.dueDate.isBefore(to))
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
                      title: 'Notifications',
                      onBack: () => Navigator.pop(context),
                    ),
                  ),
                  const SizedBox(height: 22),
                  RiseIn(
                    delay: const Duration(milliseconds: 60),
                    child: NexusDisplayHeader(
                      title: 'Activity',
                      subtitle: data == null
                          ? 'Deadlines and announcements from your workspaces.'
                          : '${dueSoon.length} due soon · ${announcements.length} announcements',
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
                      title: 'Could not load notifications',
                      message: _error is HomeServiceException
                          ? (_error as HomeServiceException).message
                          : 'Something went wrong.',
                      onRetry: () {
                        setState(() => _loading = true);
                        unawaited(_load());
                      },
                    )
                  else if (dueSoon.isEmpty && announcements.isEmpty)
                    const NexusEmptyCard(
                      icon: Icons.notifications_none_rounded,
                      tone: NexusTone.mint,
                      title: 'You’re all caught up',
                      text:
                          'Upcoming deadlines and new announcements will show up here.',
                    )
                  else ...[
                    if (dueSoon.isNotEmpty) ...[
                      const NexusSectionHeader(title: 'Due soon'),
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
                              dueSoon[i].dueDate.isBefore(DateTime.now())
                                  ? 'Overdue'
                                  : dueSoon[i].timeRemainingLabel,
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
                      const NexusSectionHeader(title: 'Announcements'),
                      const SizedBox(height: 10),
                      for (var i = 0; i < announcements.length; i++)
                        RiseIn(
                          delay: Duration(
                            milliseconds: (160 + i * 40).clamp(0, 480),
                          ),
                          offsetY: 8,
                          child: _FeedTile(
                            icon: Icons.campaign_outlined,
                            tone: NexusTone.blue,
                            title: announcements[i].title,
                            subtitle:
                                '${announcements[i].category} · ${announcements[i].postedAgoLabel}',
                            body: announcements[i].body.trim().isEmpty
                                ? null
                                : announcements[i].body.trim(),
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
      padding: const EdgeInsets.only(bottom: 8),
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
              borderRadius: BorderRadius.circular(20),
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
                          Text(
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
                        padding: EdgeInsets.only(left: 8, top: 10),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else if (onTap != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 8, top: 10),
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
