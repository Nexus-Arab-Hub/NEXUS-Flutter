import 'package:flutter/foundation.dart';

/// Join or create a workspace.
enum WorkspaceAddRequest { join, create }

/// Lets another tab (Home's first-run card) start Join or Create in the
/// Workspaces tab, so each flow exists once (with its cover upload, error
/// handling and "open the new workspace" step) and the user lands where
/// their workspaces live. The Workspaces screen consumes the value and
/// resets it to null.
final ValueNotifier<WorkspaceAddRequest?> workspaceAddRequests =
    ValueNotifier<WorkspaceAddRequest?>(null);
