import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/chat_models.dart';
import '../services/user_avatar_cache.dart';
import 'chat_theme.dart';
import 'nexus_ui/nexus_ui.dart';
import '../utils/text_direction.dart';

/// The quick reactions offered first, like WhatsApp.
const List<String> kQuickReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// What a double tap on a text message reacts with.
const String kDoubleTapReaction = '❤️';

/// Shown behind "+".
const List<String> kMoreReactions = [
  '👍', '👎', '❤️', '🔥', '😂', '🤣', '😊', '😍', '🥰', '😘',
  '😮', '😯', '😢', '😭', '😡', '🤯', '😴', '🤔', '🙄', '😅',
  '🙏', '👏', '🙌', '💪', '👌', '✌️', '🤝', '👀', '✅', '❌',
  '💯', '🎉', '🎓', '📚', '✍️', '💡', '⭐', '🌟', '💔', '🤍',
  '😁', '😆', '😉', '😎', '🥳', '🤩', '😇', '🤗', '🤭', '😬',
  '😐', '😕', '😔', '😩', '🥺', '😤', '🤦', '🤷', '👋', '💐',
];

/// WhatsApp's reaction pill under a bubble: the three most used emojis
/// and, when more than one person reacted, the total.
class MessageReactionChips extends StatelessWidget {
  const MessageReactionChips({
    super.key,
    required this.reactions,
    required this.currentUserId,
    required this.onTap,
    this.alignEnd = false,
    this.scale = kAlwaysCompleteAnimation,
  });

  /// What the pill shows for [reactions]; empty for none.
  static String look(List<ChatReaction> reactions) => reactions.isEmpty
      ? ''
      : '${_ranked(reactions, '').take(3).map((g) => g.emoji).join()}'
            '${reactions.length}';

  /// Most used first; ties keep the order they were first used in.
  static List<ChatReactionGroup> _ranked(
    List<ChatReaction> reactions,
    String currentUserId,
  ) =>
      ChatReactionGroup.of(reactions, currentUserId)
        ..sort((a, b) => b.count.compareTo(a.count));

  /// The bounce when a reaction is added or changed, as in WhatsApp.
  final Animation<double> scale;
  static final Animatable<double> bounce = Tween<double>(
    begin: .7,
    end: 1,
  ).chain(CurveTween(curve: Curves.easeOutBack));

  final List<ChatReaction> reactions;
  final String currentUserId;

  /// Opens who reacted (and lets the user remove their own).
  final VoidCallback onTap;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final ranked = _ranked(reactions, currentUserId);
    if (ranked.isEmpty) return const SizedBox.shrink();
    final p = NexusScope.of(context);
    final shown = ranked.take(3).toList();
    final total = ranked.fold<int>(0, (sum, g) => sum + g.count);
    final label = [
      for (final g in ranked) context.l10n.reactionChipLabel(g.emoji, g.count),
    ].join(', ');

    return Align(
      alignment:
          alignEnd ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          key: const ValueKey('message-reactions'),
          onTap: onTap,
          child: ScaleTransition(
            scale: scale,
            child: Container(
              constraints: const BoxConstraints(minHeight: 30),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: ChatColors.received(p),
                borderRadius: BorderRadius.circular(NexusRadius.full),
                border: Border.all(
                  // The chat's own background: a gap around the chip.
                  color: ChatColors.canvas(p),
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: p.isDark ? .3 : .08),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final g in shown)
                    Padding(
                      key: ValueKey('reaction-chip-${g.emoji}'),
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Text(g.emoji, style: const TextStyle(fontSize: 15)),
                    ),
                  if (total > 1) ...[
                    const SizedBox(width: 4),
                    Text(
                      '$total',
                      key: const ValueKey('reaction-total'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.ink2,
                      ),
                    ),
                    const SizedBox(width: 2),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The emoji bar that pops up next to a long-pressed message.
class ReactionPickerBar extends StatelessWidget {
  const ReactionPickerBar({
    super.key,
    required this.mine,
    required this.onPick,
    required this.onMore,
  });

  /// Its fixed width: 42 for each emoji and the "+", 6 at each end.
  static final double width = (kQuickReactions.length + 1) * 42 + 12;

  /// Emojis this user already put on the message (tapping one removes it).
  final Set<String> mine;
  final ValueChanged<String> onPick;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: .6, end: 1),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) => Transform.scale(
        scale: scale,
        child: Opacity(opacity: scale.clamp(0.0, 1.0), child: child),
      ),
      child: Material(
        key: const ValueKey('reaction-picker'),
        color: ChatColors.received(p),
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: .25),
        borderRadius: BorderRadius.circular(NexusRadius.full),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final emoji in kQuickReactions)
                _EmojiButton(
                  emoji: emoji,
                  selected: mine.contains(emoji),
                  onTap: () => onPick(emoji),
                ),
              Semantics(
                button: true,
                label: context.l10n.moreReactions,
                excludeSemantics: true,
                child: InkResponse(
                  key: const ValueKey('reaction-more'),
                  onTap: onMore,
                  radius: 22,
                  child: Container(
                    width: 36,
                    height: 36,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: p.ink3.withValues(alpha: .14),
                    ),
                    child: Icon(Icons.add_rounded, color: p.ink2, size: 22),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmojiButton extends StatelessWidget {
  const _EmojiButton({
    required this.emoji,
    required this.selected,
    required this.onTap,
  });

  final String emoji;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: emoji,
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey('reaction-pick-$emoji'),
        onTap: onTap,
        radius: 24,
        child: Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? p.ink3.withValues(alpha: .22) : null,
          ),
          // The circle has one size, so large text must not outgrow it.
          child: Text(
            emoji,
            textScaler: TextScaler.noScaling,
            style: const TextStyle(fontSize: 26),
          ),
        ),
      ),
    );
  }
}

/// Grid of more emojis; returns the one picked.
Future<String?> showMoreReactionsSheet(BuildContext context) {
  return showNexusSheet<String>(
    context,
    title: context.l10n.moreReactions,
    scrollable: false,
    builder: (sheetContext) => GridView.count(
      key: const ValueKey('more-reactions-grid'),
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      crossAxisCount: 8,
      children: [
        for (final emoji in kMoreReactions)
          InkResponse(
            key: ValueKey('more-reaction-$emoji'),
            onTap: () => Navigator.pop(sheetContext, emoji),
            child: Center(
              child: Text(emoji, style: const TextStyle(fontSize: 26)),
            ),
          ),
      ],
    ),
  );
}

/// WhatsApp's "N reactions" sheet: an All tab and one per emoji, each
/// person with their photo. Tapping one of the user's own rows removes it.
Future<void> showReactionsSheet(
  BuildContext context, {
  required List<ChatReaction> reactions,
  required String currentUserId,
  required String Function(String userId) nameOf,
  required ValueChanged<String> onRemoveMine,
  Future<Uint8List?> Function(String userId)? loadPhoto,
}) {
  return showNexusSheet<void>(
    context,
    title: context.l10n.reactionsCount(reactions.length),
    scrollable: false,
    builder: (sheetContext) => _ReactionsSheet(
      reactions: reactions,
      currentUserId: currentUserId,
      nameOf: nameOf,
      loadPhoto: loadPhoto,
      onRemoveMine: (emoji) {
        Navigator.pop(sheetContext);
        onRemoveMine(emoji);
      },
    ),
  );
}

class _ReactionsSheet extends StatefulWidget {
  const _ReactionsSheet({
    required this.reactions,
    required this.currentUserId,
    required this.nameOf,
    required this.onRemoveMine,
    this.loadPhoto,
  });

  final List<ChatReaction> reactions;
  final String currentUserId;
  final String Function(String userId) nameOf;
  final ValueChanged<String> onRemoveMine;
  final Future<Uint8List?> Function(String userId)? loadPhoto;

  @override
  State<_ReactionsSheet> createState() => _ReactionsSheetState();
}

class _ReactionsSheetState extends State<_ReactionsSheet> {
  /// Null = All.
  String? _emoji;
  final Map<String, Uint8List> _photos = {};

  @override
  void initState() {
    super.initState();
    for (final id in {for (final r in widget.reactions) r.userId}) {
      final cached = UserAvatarCache.instance.cachedPhotoFor(id);
      if (cached != null) _photos[id] = cached;
    }
    final load = widget.loadPhoto;
    if (load != null) {
      for (final id in {for (final r in widget.reactions) r.userId}) {
        if (_photos.containsKey(id)) continue;
        unawaited(load(id).then((bytes) {
          if (mounted && bytes != null && bytes.isNotEmpty) {
            setState(() => _photos[id] = bytes);
          }
        }, onError: (Object _) {}));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final groups = ChatReactionGroup.of(widget.reactions, widget.currentUserId)
      ..sort((a, b) => b.count.compareTo(a.count));
    final rows = [
      // The user's own reactions first, as in WhatsApp.
      for (final r in widget.reactions)
        if (r.userId == widget.currentUserId &&
            (_emoji == null || r.emoji == _emoji))
          r,
      for (final r in widget.reactions)
        if (r.userId != widget.currentUserId &&
            (_emoji == null || r.emoji == _emoji))
          r,
    ];

    Widget tab(String? emoji, String label) {
      final selected = _emoji == emoji;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: ChoiceChip(
          key: ValueKey('reactions-tab-${emoji ?? 'all'}'),
          label: Text(label),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => setState(() => _emoji = emoji),
          selectedColor: p.accent.withValues(alpha: .18),
          backgroundColor: Colors.transparent,
          side: BorderSide(
            color: selected ? p.accent : p.ink3.withValues(alpha: .3),
          ),
          labelStyle: TextStyle(
            color: p.ink,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
          shape: const StadiumBorder(),
        ),
      );
    }

    return Column(
      key: const ValueKey('reactions-sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              tab(null, '${context.l10n.reactionsAll} ${widget.reactions.length}'),
              for (final g in groups) tab(g.emoji, '${g.emoji} ${g.count}'),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final reaction in rows)
                _ReactionRow(
                  reaction: reaction,
                  isMine: reaction.userId == widget.currentUserId,
                  name: reaction.userId == widget.currentUserId
                      ? context.l10n.you
                      : widget.nameOf(reaction.userId),
                  // Initials from the real name ("You" would read "YO").
                  realName: widget.nameOf(reaction.userId),
                  photo: _photos[reaction.userId],
                  onRemove: () => widget.onRemoveMine(reaction.emoji),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReactionRow extends StatelessWidget {
  const _ReactionRow({
    required this.reaction,
    required this.isMine,
    required this.name,
    required this.realName,
    required this.photo,
    required this.onRemove,
  });

  final ChatReaction reaction;
  final bool isMine;
  final String name;
  final String realName;
  final Uint8List? photo;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final bytes = photo;
    return ListTile(
      key: ValueKey('reaction-row-${reaction.userId}-${reaction.emoji}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: NexusPersonAvatar(
        initials: nexusInitials(realName),
        tone: nexusToneFor(reaction.userId),
        size: 42,
        image: bytes == null || bytes.isEmpty
            ? null
            : Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => NexusPersonAvatar(
                  initials: nexusInitials(realName),
                  tone: nexusToneFor(reaction.userId),
                  size: 42,
                ),
              ),
      ),
      title: ContentText(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: NexusText.strong(p),
      ),
      subtitle: isMine
          ? Text(context.l10n.reactionTapToRemove, style: NexusText.cap(p))
          : null,
      trailing: Text(reaction.emoji, style: const TextStyle(fontSize: 24)),
      onTap: isMine ? onRemove : null,
    );
  }
}
