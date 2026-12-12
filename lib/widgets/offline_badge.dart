import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../utils/date_formatting.dart';
import 'nexus_ui/nexus_ui.dart';

/// "Offline · showing what was saved 5 min ago", with a retry button.
/// Shown while a screen shows the copy saved for offline use rather than
/// a fresh answer from the server.
class OfflineBadge extends StatelessWidget {
  const OfflineBadge({
    super.key,
    required this.savedAt,
    required this.onRetry,
    this.now,
  });

  final DateTime savedAt;
  final VoidCallback onRetry;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final l10n = context.l10n;
    final when = formatActivityTime(savedAt, l10n, now: now?.call());
    final text = l10n.offlineSavedWhen(when);
    return Semantics(
      container: true,
      liveRegion: true,
      label: text,
      child: Container(
        key: const Key('offline-badge'),
        padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 4, 6),
        decoration: BoxDecoration(
          color: p.ink3.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, size: 16, color: p.ink2),
            const SizedBox(width: 8),
            Expanded(
              child: ExcludeSemantics(
                child: Text(text, style: NexusText.small(p)),
              ),
            ),
            TextButton(
              key: const Key('offline-retry'),
              onPressed: onRetry,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(48, 36),
              ),
              child: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }
}
