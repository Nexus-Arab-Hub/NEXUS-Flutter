import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/message_preview_preference.dart';
import '../services/push_notification_service.dart';
import 'nexus_ui/nexus_ui.dart';

/// "Show message previews" (closed-app chat pushes on this device).
///
/// Shows the last choice the server confirmed for this account (on by
/// default). A toggle is sent explicitly; the switch only moves once the
/// server acknowledges it. On failure the previous choice stays and Retry
/// sends the same choice again.
class MessagePreviewsRow extends StatefulWidget {
  const MessagePreviewsRow({super.key, this.controller});

  /// Defaults to [PushNotificationService.instance].
  final MessagePreviewsController? controller;

  @override
  State<MessagePreviewsRow> createState() => _MessagePreviewsRowState();
}

class _MessagePreviewsRowState extends State<MessagePreviewsRow> {
  MessagePreviewsController get _controller =>
      widget.controller ?? PushNotificationService.instance;

  bool _confirmed = MessagePreviewPreference.defaultValue;
  bool _saving = false;

  /// The choice that failed to save, offered again by Retry.
  bool? _failedChoice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final value = await _controller.loadMessagePreviews();
    if (mounted && !_saving) setState(() => _confirmed = value);
  }

  Future<void> _choose(bool value) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failedChoice = null;
    });
    final ok = await _controller.setMessagePreviews(value);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) {
        _confirmed = value;
      } else {
        _failedChoice = value;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final l10n = context.l10n;
    final tile = nexusToneColors(NexusTone.maroon, p);
    final failed = _failedChoice;
    return GlassSurface(
      flatInGroup: true,
      key: const ValueKey('message-previews-row'),
      radius: 22,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              NexusIconTile(
                icon: Icons.mark_chat_unread_outlined,
                background: tile.bg,
                foreground: tile.fg,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.showMessagePreviews, style: NexusText.strong(p)),
                    const SizedBox(height: 2),
                    Text(
                      l10n.showMessagePreviewsHelp,
                      style: NexusText.cap(p),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 52,
                height: 48,
                child: Center(
                  child: _saving
                      ? SizedBox(
                          key: const ValueKey('message-previews-saving'),
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.primary,
                          ),
                        )
                      : NexusSwitch(
                          key: const ValueKey('message-previews-switch'),
                          value: _confirmed,
                          semanticLabel: l10n.showMessagePreviews,
                          onChanged: _choose,
                        ),
                ),
              ),
            ],
          ),
          if (failed != null) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded, size: 18, color: p.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.messagePreviewsSaveFailed,
                      key: const ValueKey('message-previews-error'),
                      style: NexusText.cap(p).copyWith(color: p.danger),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('message-previews-retry'),
                    onPressed: () => _choose(failed),
                    style: TextButton.styleFrom(
                      foregroundColor: p.accent,
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
