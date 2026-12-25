import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/l10n.dart';
import '../utils/date_formatting.dart';
import '../local_storage/models/message_receipt_row.dart';
import '../models/chat_models.dart';
import '../widgets/message_status_tick.dart';
import '../widgets/nexus_ui/nexus_ui.dart';

/// Loads the receipts of the message, keyed by member id.
typedef MessageReceiptsLoader =
    Future<Map<String, MessageReceiptTimes>> Function();

/// "Today, 4:12 PM", "Yesterday, 4:12 PM", then the date and time.
@visibleForTesting
String messageInfoTime(DateTime utc, AppLocalizations l10n, {DateTime? now}) {
  final locale = l10n.localeName;
  final t = utc.toLocal();
  final at = now ?? DateTime.now();
  final days = calendarDaysBetween(t, at);
  final time = latinDigits(DateFormat.jm(locale).format(t));
  if (days == 0) return '${l10n.today}, $time';
  if (days == 1) {
    return '${l10n.messageInfoYesterday}, $time';
  }
  final date = latinDigits(t.year == at.year
      ? DateFormat.MMMd(locale).format(t)
      : DateFormat.yMMMd(locale).format(t));
  return '$date, $time';
}

/// WhatsApp-style "Message info" for one of your own messages: the message
/// itself, then who read it and when, who it was delivered to, and (in a
/// group) who has neither yet. Updates live while open.
class MessageInfoScreen extends StatefulWidget {
  const MessageInfoScreen({
    super.key,
    required this.message,
    required this.preview,
    required this.isGroup,
    required this.members,
    required this.loadReceipts,
    this.photos = const {},
    this.changes,
    this.readReceiptsEnabled = true,
    this.previewPlays = false,
  });

  final ChatMessage message;

  /// The message as it looks in the chat.
  final Widget preview;

  /// The preview is a voice note that can be played here.
  final bool previewPlays;
  final bool isGroup;

  /// The OTHER members of the chat (not the current user).
  final List<ChatMember> members;
  final MessageReceiptsLoader loadReceipts;
  final Map<String, Uint8List> photos;

  /// Fires when a receipt for this chat arrives; the screen reloads.
  final Stream<void>? changes;

  /// The current user's own privacy choice. Off: like WhatsApp, they don't
  /// see read receipts of others either. Direct chats only: groups always
  /// send and show them.
  final bool readReceiptsEnabled;

  @override
  State<MessageInfoScreen> createState() => _MessageInfoScreenState();
}

class _MessageInfoScreenState extends State<MessageInfoScreen> {
  Map<String, MessageReceiptTimes>? _receipts;
  StreamSubscription<void>? _sub;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = widget.changes?.listen((_) {
      // Let the receipt be written first; several in a row load once.
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 300), _load);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await widget.loadReceipts();
      if (mounted) setState(() => _receipts = r);
    } catch (_) {
      if (mounted) setState(() => _receipts ??= const {});
    }
  }

  /// Groups share read receipts whatever the setting, as their ticks do.
  bool get _showRead => widget.isGroup || widget.readReceiptsEnabled;

  String _readTime(BuildContext context, MessageReceiptTimes? r) =>
      _when(context, r?.readAt, inferred: r?.readInferred ?? false);

  String _deliveredTime(BuildContext context, MessageReceiptTimes? r) {
    // Known only because it was read: the read's time says nothing about
    // when it arrived (and would give the read away when that is hidden).
    if (r != null && r.deliveredInferred && r.readAt != null) {
      return context.l10n.messageInfoTimeUnknown;
    }
    return _when(
      context,
      r?.deliveredAt,
      inferred: r?.deliveredInferred ?? false,
    );
  }

  String _when(BuildContext context, DateTime? utc, {bool inferred = false}) {
    if (utc == null) return context.l10n.messageInfoWaiting;
    final when = _clock(context, utc);
    return inferred ? context.l10n.messageInfoBefore(when) : when;
  }

  String _clock(BuildContext context, DateTime utc) =>
      messageInfoTime(utc, context.l10n);

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final l10n = context.l10n;
    final receipts = _receipts;

    return Scaffold(
      backgroundColor: p.ground,
      body: SafeArea(
        bottom: false,
        child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                // The same header as the conversation's own info page.
                NexusTopRow(
                  title: l10n.messageInfo,
                  onBack: () => Navigator.maybePop(context),
                ),
                const SizedBox(height: 18),
                // The message, as in the chat.
                IgnorePointer(
                  ignoring: !widget.previewPlays,
                  child: widget.preview,
                ),
                const SizedBox(height: 20),
                if (receipts == null)
                  const Center(
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                else if (widget.isGroup)
                  ..._groupSections(context, p, receipts)
                else
                  _directSection(context, p, receipts),
                if (receipts != null)
                  if (_note(context, receipts) case final note?) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      note.text,
                      key: ValueKey(note.key),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.ink3, fontSize: 13),
                    ),
                  ),
                ],
              ],
        ),
      ),
    );
  }

  /// Why "Read" is missing or may never come, in a direct chat. The server
  /// does not say whether the other person turned their receipts off.
  ({String key, String text})? _note(
    BuildContext context,
    Map<String, MessageReceiptTimes> receipts,
  ) {
    if (!_showRead) {
      return (
        key: 'info-receipts-off',
        text: context.l10n.messageInfoReceiptsOff,
      );
    }
    final other = widget.members.firstOrNull;
    if (widget.isGroup || other == null) return null;
    final r = receipts[other.userId];
    if (r?.deliveredAt == null || r?.readAt != null) return null;
    final name = other.displayName.trim().isEmpty
        ? other.username
        : other.displayName.trim();
    if (name.isEmpty) return null;
    return (
      key: 'info-peer-may-hide',
      text: context.l10n.messageInfoPeerMayHide(name),
    );
  }

  Widget _directSection(
    BuildContext context,
    NexusPalette p,
    Map<String, MessageReceiptTimes> receipts,
  ) {
    final l10n = context.l10n;
    final other = widget.members.isEmpty ? null : widget.members.first;
    final r = receipts[other?.userId];
    return _Card(
      children: [
        if (_showRead)
          _StatusRow(
            key: const ValueKey('info-read'),
            ticks: _Ticks.read,
            label: l10n.messageInfoRead,
            time: _readTime(context, r),
          ),
        _StatusRow(
          key: const ValueKey('info-delivered'),
          ticks: _Ticks.delivered,
          label: l10n.messageInfoDelivered,
          time: _deliveredTime(context, r),
        ),
      ],
    );
  }

  List<Widget> _groupSections(
    BuildContext context,
    NexusPalette p,
    Map<String, MessageReceiptTimes> receipts,
  ) {
    final l10n = context.l10n;
    final read = <(ChatMember, MessageReceiptTimes)>[];
    final delivered = <(ChatMember, MessageReceiptTimes)>[];
    final waiting = <ChatMember>[];
    for (final m in widget.members) {
      final r = receipts[m.userId];
      if (r?.readAt != null) {
        read.add((m, r!));
      } else if (r?.deliveredAt != null) {
        delivered.add((m, r!));
      } else {
        waiting.add(m);
      }
    }
    // Newest first, as on WhatsApp.
    read.sort((a, b) => b.$2.readAt!.compareTo(a.$2.readAt!));
    delivered.sort((a, b) => b.$2.deliveredAt!.compareTo(a.$2.deliveredAt!));

    Widget section({
      required Key key,
      required _Ticks ticks,
      required String title,
      required List<Widget> rows,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: _Card(
          key: key,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: p.ink2,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (ticks != _Ticks.none) _TickIcon(ticks: ticks),
                ],
              ),
            ),
            ...rows,
            const SizedBox(height: 6),
          ],
        ),
      );
    }

    Widget person(ChatMember m, String? time) => _PersonRow(
      key: ValueKey('info-member-${m.userId}'),
      member: m,
      photo: widget.photos[m.userId],
      time: time,
    );

    return [
      section(
        key: const ValueKey('info-read-by'),
        ticks: _Ticks.read,
        title: l10n.messageInfoReadBy,
        rows: read.isEmpty
            ? [_EmptyRow(text: '—')]
            : [for (final (m, t) in read) person(m, _readTime(context, t))],
      ),
      if (delivered.isNotEmpty || (read.isEmpty && waiting.isNotEmpty))
        section(
          key: const ValueKey('info-delivered-to'),
          ticks: _Ticks.delivered,
          title: l10n.messageInfoDeliveredTo,
          rows: delivered.isEmpty
              ? [_EmptyRow(text: '—')]
              : [for (final (m, t) in delivered)
                    person(m, _deliveredTime(context, t))],
        ),
      if (waiting.isNotEmpty)
        section(
          key: const ValueKey('info-remaining'),
          ticks: _Ticks.none,
          title: l10n.messageInfoRemaining(waiting.length),
          rows: [for (final m in waiting) person(m, null)],
        )
      else if (read.length == widget.members.length &&
          widget.members.isNotEmpty)
        Center(
          child: Text(
            l10n.messageInfoEveryoneRead,
            style: TextStyle(color: p.ink3, fontSize: 13),
          ),
        ),
    ];
  }
}

enum _Ticks { read, delivered, none }

class _TickIcon extends StatelessWidget {
  const _TickIcon({required this.ticks});
  final _Ticks ticks;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Icon(
      Icons.done_all_rounded,
      size: 18,
      color: ticks == _Ticks.read ? readTickOnSurface(p) : p.ink3,
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.glassTop,
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        border: Border.all(color: p.glassBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    super.key,
    required this.ticks,
    required this.label,
    required this.time,
  });
  final _Ticks ticks;
  final String label;
  final String time;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        children: [
          _TickIcon(ticks: ticks),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: p.ink,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(time, style: TextStyle(color: p.ink3, fontSize: 13)),
        ],
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.member,
    required this.photo,
    required this.time,
  });
  final ChatMember member;
  final Uint8List? photo;
  final String? time;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final name = member.displayName.trim().isNotEmpty
        ? member.displayName.trim()
        : member.username.trim();
    final initials = name.isEmpty
        ? '?'
        : name
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .take(2)
              .map((w) => w.characters.first.toUpperCase())
              .join();
    final bytes = photo;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          NexusPersonAvatar(
            initials: initials,
            // The person's colour everywhere else in the chat.
            tone: nexusToneFor(member.userId),
            size: 40,
            image: bytes == null || bytes.isEmpty
                ? null
                : Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => NexusPersonAvatar(
                      initials: initials,
                      tone: nexusToneFor(member.userId),
                      size: 40,
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (time != null) ...[
                  const SizedBox(height: 2),
                  Text(time!, style: TextStyle(color: p.ink3, fontSize: 13)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyRow extends StatelessWidget {
  const _EmptyRow({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Text(text, style: TextStyle(color: p.ink3)),
    );
  }
}
