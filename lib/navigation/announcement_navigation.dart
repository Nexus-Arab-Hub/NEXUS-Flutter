import 'package:flutter/material.dart';

import '../models/home_models.dart';
import '../screens/announcements_screen.dart';
import '../services/workspace_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';

/// Opens [announcement] in its workspace's announcements, scrolled to it.
/// The page needs the viewer's role there (it decides edit / pin /
/// delete), so it is asked for first. [onResolved] runs once that request
/// ends, before the page opens or the error shows.
Future<void> openAnnouncement(
  BuildContext context,
  WorkspaceService service,
  Announcement announcement, {
  required VoidCallback onResolved,
}) async {
  final workspace = announcement.workspace;
  if (!announcement.canOpen || workspace == null) return;
  try {
    final role = await service.getMyRole(announcement.workspaceId);
    if (!context.mounted) return;
    onResolved();
    await Navigator.push<void>(
      context,
      nexusPushRoute((context) => AnnouncementsScreen(
            workspaceId: announcement.workspaceId,
            role: role,
            workspaceTitle: workspace.title,
            focusAnnouncementId: announcement.id,
          )),
    );
  } on WorkspaceServiceException catch (e) {
    if (!context.mounted) return;
    onResolved();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.message)));
  }
}
