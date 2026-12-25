import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/theme/app_typography.dart';

import '../models/chat_models.dart';
import '../models/download_progress.dart';
import '../models/message_format.dart';
import '../models/text_match.dart';
import 'package:flutter/gestures.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/link_preview_service.dart';
import '../services/sticker_store.dart';
import 'chat_preview_text.dart';
import 'chat_theme.dart';
import 'message_status_tick.dart';
import 'nexus_ui/nexus_ui.dart';
import 'swipe_to_reply.dart';
import '../l10n/l10n.dart';
import 'change_bounce.dart';
import 'chat_reactions.dart';
import 'message_text_style.dart';
import '../utils/text_direction.dart';

export 'message_text_style.dart' show kMyBubbleInset;

/// Second-line text in my bubble (file size, "Forwarded", a link's site):
/// quieter than white, still 4.5:1 on the lightest end of every chat colour.
const Color kMyBubbleInk2 = Color(0xF2FFFFFF);

/// Fill of other people's bubbles: a raised surface above the chat ground.
Color receivedBubbleFill(NexusPalette p) =>
    p.isDark ? ChatColors.received(p) : p.glassTop;

/// Hairline around other people's bubbles (about 1.6:1 against the fill in
/// light mode, 1.8:1 against the ground in dark mode).
Color receivedBubbleBorder(NexusPalette p) =>
    p.isDark ? const Color(0xFF524246) : const Color(0xFFCDBFC1);

/// The bubble itself inside its row, for the menu that opens beside it.
const messageBubbleKey = ValueKey('message-bubble');

class ConversationMessageBubble extends StatelessWidget {
  final ChatMessage message;

  /// Several photos sent together, shown as one 2×2 album (as WhatsApp
  /// does), oldest first; [message] is the newest (its time and ticks).
  /// Each photo's bytes are in [albumImageBytes], in the same order.
  final List<ChatMessage>? album;
  final List<Uint8List?>? albumImageBytes;

  /// Per album photo: waiting for a tap (Media auto-download).
  final List<bool>? albumWaitsForTap;
  final ValueChanged<ChatMessage>? onOpenAlbumPhoto;
  final bool isHighlighted;
  final bool selectionMode;
  final bool isSelected;
  final VoidCallback? onSelect;
  final String searchQuery;

  /// The in-chat search's current result: its matches get a stronger
  /// colour than the other results' so it stands out.
  final bool isActiveSearchMatch;

  /// Double tap on the bubble (the chat reacts with ❤️ on text messages).
  final VoidCallback? onDoubleTap;

  /// Starts a reply to this message — triggered by swiping the bubble.
  /// Null disables swipe-to-reply.
  final VoidCallback? onReply;

  /// Swipe the other way on your own sent message: message info.
  final VoidCallback? onInfo;
  final VoidCallback onRetry;
  final VoidCallback? onDeleteUnsent;

  /// Delete FOR EVERYONE: sends the existing DELETE_MESSAGE request; the
  /// server decides whether the caller is allowed.
  final ValueChanged<ChatMessage>? onDeleteMessage;

  /// Delete FOR ME: hides the message from this account's local history
  /// only. Never touches the server or other participants.
  final ValueChanged<ChatMessage>? onDeleteForMe;
  final VoidCallback? onDownloadAttachment;

  /// Opens a video attachment in the in-app player. Falls back to
  /// [onDownloadAttachment] when null.
  final VoidCallback? onPlayVideo;

  /// "Make sticker" from a photo message (shown in the long-press menu).
  final ValueChanged<ChatMessage>? onMakeSticker;

  /// "Add to / Remove from favourites" on a sticker message.
  final ValueChanged<ChatMessage>? onToggleFavouriteSticker;

  /// Tap on the sender's photo in a group (view profile / message them).
  final ValueChanged<ChatMessage>? onSenderTap;

  /// Empty room at the start edge (the list's own margin). It is part of the
  /// sender avatar's touch area, which is wider than the small photo.
  final double startInset;
  final ValueChanged<ChatMessage>? onPlayVoice;
  final ValueChanged<ChatReplyPreview>? onReplyPreviewTap;
  final bool isPlayingVoice;
  final bool isVoicePaused;
  final ValueNotifier<Duration>? voicePositionNotifier;
  final ValueChanged<Duration>? onSeekVoice;

  /// Right click. Without it, the same as [onSelect].
  final VoidCallback? onOpenMenu;
  final Uint8List? photo;
  final bool readReceiptsEnabled;
  final bool hideAvatar;
  final bool isGroup;
  final bool showSenderHeader;
  final bool showSenderAvatar;
  final bool groupedWithPrevious;
  final bool groupedWithNext;

  /// Actual image bytes for inline image rendering.
  ///
  /// This is supplied by the screen after resolving the persisted asset_id
  /// through the documented conversation download flow/cache.
  final Uint8List? inlineImageBytes;
  final bool inlineImageFailed;

  /// Not downloaded on this connection (Media auto-download): the photo
  /// shows its size and downloads when tapped.
  final bool inlineImageWaitsForTap;
  final List<double>? voiceWaveform;
  final Uint8List? videoThumbnail;

  /// The chat's running downloads: a video shows how much has arrived
  /// ("3.1 / 12.4 MB" and a ring) while it downloads.
  final ChatDownloadProgress? downloadProgress;

  /// Chat theme gradient for MY bubbles (light → deep). Null = maroon.
  final List<Color>? themeColors;

  /// Voice playback speed shown on the playing voice note (1.0, 1.5, 2.0).
  final double voiceSpeed;

  /// Cycles the playback speed of the playing voice note.
  final VoidCallback? onVoiceSpeed;

  /// Marks this user's own reaction chips.
  final String currentUserId;

  /// Tap on the reaction chips: who reacted, remove mine.
  final ValueChanged<ChatMessage>? onReactionsTap;

  /// A very long text shows its first lines and "Read more" until the
  /// screen, told by [onExpand], sets [isExpanded]. [onExpand] gets how much
  /// taller the text becomes, or null when it opened by itself for the
  /// current search result. Without [onExpand] the text is always whole.
  final bool isExpanded;
  final ValueChanged<double?>? onExpand;

  const ConversationMessageBubble({
    super.key,
    required this.message,
    this.album,
    this.albumImageBytes,
    this.albumWaitsForTap,
    this.onOpenAlbumPhoto,
    required this.isHighlighted,
    this.selectionMode = false,
    this.isSelected = false,
    this.onSelect,
    this.onOpenMenu,
    required this.searchQuery,
    this.isActiveSearchMatch = false,
    this.onDoubleTap,
    this.onReply,
    this.onInfo,
    required this.onRetry,
    this.onDeleteUnsent,
    this.onDeleteMessage,
    this.onDeleteForMe,
    this.onDownloadAttachment,
    this.onPlayVideo,
    this.onMakeSticker,
    this.onToggleFavouriteSticker,
    this.onSenderTap,
    this.startInset = 0,
    this.onPlayVoice,
    this.onReplyPreviewTap,
    this.isPlayingVoice = false,
    this.isVoicePaused = false,
    this.voicePositionNotifier,
    this.onSeekVoice,
    this.photo,
    this.readReceiptsEnabled = true,
    this.hideAvatar = false,
    this.isGroup = false,
    this.showSenderHeader = true,
    this.showSenderAvatar = true,
    this.groupedWithPrevious = false,
    this.groupedWithNext = false,
    this.inlineImageBytes,
    this.inlineImageFailed = false,
    this.inlineImageWaitsForTap = false,
    this.voiceWaveform,
    this.videoThumbnail,
    this.downloadProgress,
    this.themeColors,
    this.voiceSpeed = 1.0,
    this.onVoiceSpeed,
    this.currentUserId = '',
    this.onReactionsTap,
    this.isExpanded = false,
    this.onExpand,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final isMe = message.isMe;
    final maxBubbleWidth = _maxWidth(context);

    final selectable = !_isDeletedMessage && onSelect != null;
    final attachment = message.attachment;
    final media =
        !_isDeletedMessage &&
        !_isSticker &&
        attachment != null &&
        (_isImageAttachment(attachment) || hasVideoMessageAttachment(message));
    // A captioned photo keeps its time under the caption (as in WhatsApp).
    final caption = media ? messageCaption(message) : null;
    final overlayTime = (media && caption == null) || _isSticker;
    final radius = _bubbleRadius(context);
    // WhatsApp's tail: on the last bubble of a run, at the bottom corner on
    // the sender's side. Every bubble keeps the tail's room so a run lines up.
    // Not on a photo or video that fills its bubble: the tail would be a
    // lone triangle of another colour beside it.
    final hasTail =
        !overlayTime && !_isDeletedMessage && !groupedWithNext;
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final tailRight = message.isMe == ltr;
    final shapedRadius = hasTail
        ? (tailRight
              ? radius.copyWith(bottomRight: Radius.zero)
              : radius.copyWith(bottomLeft: Radius.zero))
        : radius;
    // Photos and videos fill the bubble on every side (as in the new
    // WhatsApp): no strip of its colour under them. Only a caption keeps a
    // little room below.
    final mediaBottom = caption == null ? 0.0 : 3.0;
    final innerRadius = BorderRadius.only(
      topLeft: shapedRadius.topLeft,
      topRight: shapedRadius.topRight,
      bottomLeft: _less(shapedRadius.bottomLeft, mediaBottom),
      bottomRight: _less(shapedRadius.bottomRight, mediaBottom),
    );
    final tailRoom = _isSticker || _isDeletedMessage
        ? EdgeInsets.zero
        : tailRight
        ? const EdgeInsets.only(right: ChatBubbleShape.tailWidth)
        : const EdgeInsets.only(left: ChatBubbleShape.tailWidth);
    final footer = _BubbleFooter(
      message: message,
      readReceiptsEnabled: readReceiptsEnabled,
      isGroup: isGroup,
      onMedia: overlayTime,
      themed: themeColors != null,
    );
    final incomingGroup = !isMe && isGroup && !_isDeletedMessage;
    final senderName = _senderDisplayName(message);
    final avatarShown = incomingGroup && showSenderAvatar && !_isVoiceMessage;
    // The selection tint starts at the bubble, not at the screen's edge.
    final inset = EdgeInsetsDirectional.only(start: startInset);
    Widget withAvatarTap(Widget row) {
      final padded = selectionMode ? row : Padding(padding: inset, child: row);
      if (!avatarShown) return padded;
      // The photo is 28 wide; the touch area takes the empty room around it
      // too (the margin, the gap before the bubble, the row's height).
      return Stack(
        children: [
          padded,
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: (selectionMode ? 0 : startInset) + 36,
            child: Semantics(
              button: onSenderTap != null,
              label: senderName,
              child: GestureDetector(
                key: const ValueKey('message-sender-avatar'),
                behavior: HitTestBehavior.opaque,
                onTap: onSenderTap == null || selectionMode
                    ? null
                    : () => onSenderTap!(message),
              ),
            ),
          ),
        ],
      );
    }

    Widget bubble = SwipeToReply(
      enabled: !_isDeletedMessage && !selectionMode,
      onReply: onReply,
      onInfo: isMe && message.seqId != null ? onInfo : null,
      child: Padding(
        padding: EdgeInsets.only(
          top: groupedWithPrevious ? 1 : 5,
          bottom: groupedWithNext ? 1 : 5,
        ),
        child: withAvatarTap(
          Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: isMe
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            if (!isMe && isGroup) ...[
              if (!incomingGroup || !showSenderAvatar || _isVoiceMessage)
                const SizedBox(width: 28)
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: ExcludeSemantics(
                    child: _MessageAvatar(
                      path: message.senderAvatar,
                      photo: photo,
                      hidePhoto: hideAvatar,
                      name: senderName,
                      seed: message.senderId,
                    ),
                  ),
                ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: IntrinsicWidth(
                child: ConstrainedBox(
                  constraints: _isVoiceMessage
                      // The note's own 252 + 2×11 padding, plus the tail's room.
                      ? const BoxConstraints.tightFor(
                          width: 274 + ChatBubbleShape.tailWidth,
                        )
                      : BoxConstraints(maxWidth: maxBubbleWidth),
                  child: Column(
                    crossAxisAlignment: isMe
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (incomingGroup && showSenderHeader) ...[
                        _SenderMetaLine(message: message),
                        const SizedBox(height: 4),
                      ],
                      GestureDetector(
                        key: messageBubbleKey,
                        behavior: HitTestBehavior.opaque,
                        onDoubleTap: message.isDeleted ? null : onDoubleTap,
                        onLongPress: _isDeletedMessage
                            ? null
                            : onSelect ?? () => _showMessageActions(context),
                        onSecondaryTap: selectable ? onOpenMenu ?? onSelect : null,
                        child: Padding(
                          padding: hasTail ? EdgeInsets.zero : tailRoom,
                          child: DecoratedBox(
                            decoration: _isSticker
                                ? BoxDecoration(
                                    borderRadius: BorderRadius.circular(NexusRadius.lg),
                                    border: isHighlighted
                                        ? Border.all(
                                            color: p.focusBorder,
                                            width: 2,
                                          )
                                        : null,
                                  )
                                : _bubbleDecoration(
                                    p,
                                    shapedRadius,
                                    tail: hasTail,
                                    tailRight: tailRight,
                                  ),
                            child: Padding(
                              padding:
                                  (_isSticker
                                      ? EdgeInsets.zero
                                      : media
                                      ? EdgeInsets.only(
                                          bottom: mediaBottom,
                                        )
                                      : EdgeInsets.symmetric(
                                          horizontal: _isDeletedMessage
                                              ? 12
                                              : 11,
                                          vertical: 7,
                                        )) +
                                  (hasTail ? tailRoom : EdgeInsets.zero),
                              child: _buildBubbleContent(
                                context,
                                footer,
                                overlayTime,
                                innerRadius,
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Here without reactions too, so that the first one
                      // is seen as a change.
                      ChangeBounce<String>(
                        value: _isDeletedMessage
                            ? ''
                            : MessageReactionChips.look(message.reactions),
                        when: (_, now) => now.isNotEmpty,
                        scale: MessageReactionChips.bounce,
                        duration: const Duration(milliseconds: 220),
                        builder: (context, scale) =>
                            message.reactions.isEmpty || _isDeletedMessage
                            ? const SizedBox.shrink()
                            // Overlaps the bubble's lower edge, like
                            // WhatsApp, but stays clear of its last line.
                            : _ReactionTouchArea(
                                child: Transform.translate(
                                  offset: const Offset(0, -5),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    child: MessageReactionChips(
                                      reactions: message.reactions,
                                      currentUserId: currentUserId,
                                      alignEnd: isMe,
                                      scale: scale,
                                      onTap: () =>
                                          onReactionsTap?.call(message),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      if (message.status == ChatMessageStatus.failed) ...[
                        const SizedBox(height: 4),
                        _FailureActionLine(
                          message: message,
                          onRetry: onRetry,
                          onDelete: onDeleteUnsent,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
          ),
        ),
      ),
    );
    if (incomingGroup) {
      bubble = Semantics(
        container: true,
        label: showSenderHeader ? null : senderName,
        child: bubble,
      );
    }
    if (!selectionMode) return bubble;

    // One item for a screen reader: what the message says, whether it is
    // selected, and the tap that selects it.
    return Padding(
      padding: inset,
      child: MergeSemantics(
        child: Semantics(
          selected: selectable ? isSelected : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: selectable ? onSelect : null,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isSelected ? p.accent.withValues(alpha: .14) : null,
                borderRadius: BorderRadius.circular(NexusRadius.md),
              ),
              child: Stack(
                children: [
                  IgnorePointer(child: bubble),
                  // In the free room beside the bubble: nothing moves when
                  // selecting starts, and the choice is not colour alone.
                  if (selectable)
                    PositionedDirectional(
                      start: isMe ? 6 : null,
                      end: isMe ? null : 6,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: Icon(
                          key: ValueKey(
                            isSelected
                                ? 'message-selected'
                                : 'message-not-selected',
                          ),
                          isSelected
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          size: 22,
                          color: isSelected ? p.accent : p.ink3,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool get _isDeletedMessage =>
      message.isDeleted || message.kind == ChatMessageKind.deleted;

  bool get _isVoiceMessage {
    final attachment = message.attachment;
    return !_isDeletedMessage &&
        (message.kind == ChatMessageKind.voice ||
            (attachment != null && _isVoiceOrAudioAttachment(attachment)));
  }

  static String _senderDisplayName(ChatMessage message) {
    final name = message.senderName.trim();
    if (name.isNotEmpty) return name;
    final username = message.senderUsername.trim();
    return username.isEmpty ? currentL10n().unknownSender : username;
  }

  /// A sticker: an image attachment whose name starts with `sticker_`.
  /// Drawn without the bubble, like WhatsApp.
  bool get _isSticker => _isStickerMessage(message);

  bool get _canFavouriteSticker =>
      onToggleFavouriteSticker != null &&
      _isSticker &&
      inlineImageBytes != null &&
      inlineImageBytes!.isNotEmpty;

  /// WhatsApp-style sticker sheet: the sticker large and one button that
  /// adds it to favourites, or removes it when it is already saved.
  Future<void> _showStickerSheet(BuildContext context) async {
    final bytes = inlineImageBytes;
    if (bytes == null || bytes.isEmpty) return;
    await StickerStore.instance.warmUp();
    if (!context.mounted) return;
    final isFavourite = StickerStore.instance.isFavouriteBytes(bytes);
    await showNexusSheet<void>(
      context,
      title: context.l10n.sticker,
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.memory(
            bytes,
            key: const ValueKey('sticker-sheet-image'),
            width: 180,
            height: 180,
            fit: BoxFit.contain,
            gaplessPlayback: true,
          ),
          const SizedBox(height: 20),
          NexusButton(
            key: const ValueKey('sticker-sheet-favourite'),
            label: isFavourite
                ? context.l10n.removeFromFavourites
                : context.l10n.addToFavourites,
            leadingIcon: isFavourite
                ? Icons.star_outline_rounded
                : Icons.star_rounded,
            tone: isFavourite ? NexusButtonTone.soft : NexusButtonTone.primary,
            onPressed: () {
              Navigator.pop(sheetContext);
              onToggleFavouriteSticker!.call(message);
            },
          ),
        ],
      ),
    );
  }

  bool get _canMakeSticker =>
      onMakeSticker != null && canMakeMessageSticker(message, inlineImageBytes);

  /// Tinted bubble for others, maroon for mine (design `.b-them` /
  /// `.b-me`), a soft pill for deleted messages.
  static Radius _less(Radius r, double by) =>
      Radius.circular(math.max(0, r.x - by));

  Decoration _bubbleDecoration(
    NexusPalette p,
    BorderRadius radius, {
    bool tail = false,
    bool tailRight = true,
  }) {
    final highlightBorder = isHighlighted
        ? Border.all(color: p.focusBorder, width: 2)
        : null;

    if (_isDeletedMessage) {
      return BoxDecoration(
        color: p.isDark
            ? Colors.white.withValues(alpha: .06)
            : Colors.white.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(NexusRadius.full),
        border: highlightBorder,
      );
    }

    if (message.isMe) {
      // A failed message keeps its full colour (faded, its text was too
      // pale to read); the icon and the red line under it say it failed.
      // Same colours Profile's "Chat bubble color" swatch shows.
      final base = themeColors != null
          ? themeColors!
          : chatBubbleColors(0, dark: p.isDark);
      final alpha = themeColors != null
          ? .94
          : p.isDark
          ? .88
          : .92;
      return ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [for (final c in base) c.withValues(alpha: alpha)],
        ),
        shape: ChatBubbleShape(
          radius: radius,
          tail: tail,
          tailRight: tailRight,
          side:
              highlightBorder?.top ??
              BorderSide(color: Colors.white.withValues(alpha: .12)),
        ),
      );
    }

    // Received: a raised surface with a visible hairline so it separates
    // from the chat background in both themes (was ~1.1:1 against ground).
    return ShapeDecoration(
      color: receivedBubbleFill(p),
      shape: ChatBubbleShape(
        radius: radius,
        tail: tail,
        tailRight: tailRight,
        side:
            highlightBorder?.top ?? BorderSide(color: receivedBubbleBorder(p)),
      ),
    );
  }

  /// "Delete for me" needs the server identity (conversation_id, seq_id) to
  /// key the local record, so unsent messages (no seq_id) use the existing
  /// unsent-delete path instead.
  bool get _canDeleteForMe =>
      !(message.isDeleted || message.kind == ChatMessageKind.deleted) &&
      message.seqId != null &&
      onDeleteForMe != null;

  bool get _canDeleteUnsent =>
      message.canDeleteUnsentMessage && onDeleteUnsent != null;

  bool get _canDeleteForEveryone =>
      !(message.isDeleted || message.kind == ChatMessageKind.deleted) &&
      message.seqId != null &&
      onDeleteMessage != null;

  String? get _deleteDisabledReason {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return currentL10n().messageAlreadyDeleted;
    }

    if (message.canDeleteUnsentMessage) {
      return onDeleteUnsent == null ? currentL10n().deleteUnavailable : null;
    }

    if (message.seqId == null) {
      return currentL10n().messageIsNotSentYet;
    }

    if (onDeleteMessage == null) {
      return currentL10n().deleteUnavailable;
    }

    return null;
  }

  void _showMessageActions(BuildContext context) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return;
    }

    // The entry stays usable when only "Delete for me" is possible (e.g.
    // delete-for-everyone callback missing); the choice sheet then shows
    // just the available option.
    final canDelete =
        _canDeleteUnsent || _canDeleteForEveryone || _canDeleteForMe;
    final disabledReason = canDelete ? null : _deleteDisabledReason;

    final l10n = context.l10n;
    final canRetry =
        message.isMe &&
        message.seqId == null &&
        message.isEligibleForRetry() &&
        (message.status == ChatMessageStatus.pending ||
            message.status == ChatMessageStatus.failed);
    final isFavourite =
        _canFavouriteSticker &&
        StickerStore.instance.isFavouriteBytes(inlineImageBytes!);

    void delete() {
      if (_canDeleteUnsent) {
        // Unsent drafts only exist locally: unchanged.
        onDeleteUnsent!.call();
      } else if (context.mounted) {
        showConversationDeleteChoice(
          context,
          onDeleteForMe: _canDeleteForMe
              ? () => onDeleteForMe!.call(message)
              : null,
          onDeleteForEveryone: _canDeleteForEveryone
              ? () => onDeleteMessage!.call(message)
              : null,
        );
      }
    }

    showNexusSheet<void>(
      context,
      title: l10n.message,
      builder: (sheetContext) {
        VoidCallback closing(VoidCallback action) => () {
          Navigator.pop(sheetContext);
          action();
        };
        return Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            if (_canFavouriteSticker)
              NexusActRow(
                icon: isFavourite
                    ? Icons.star_outline_rounded
                    : Icons.star_rounded,
                tone: NexusTone.amber,
                title: isFavourite
                    ? l10n.removeFromFavourites
                    : l10n.addToFavourites,
                onTap: closing(() => onToggleFavouriteSticker!.call(message)),
              ),
            if (_canMakeSticker)
              NexusActRow(
                icon: Icons.auto_awesome_outlined,
                title: l10n.makeSticker,
                onTap: closing(() => onMakeSticker!.call(message)),
              ),
            if (canRetry)
              NexusActRow(
                icon: Icons.refresh_rounded,
                title: l10n.retrySend2,
                onTap: closing(onRetry),
              ),
            NexusActRow(
              icon: Icons.delete_outline_rounded,
              title: l10n.deleteMessage2,
              caption: disabledReason,
              danger: true,
              onTap: canDelete ? closing(delete) : null,
            ),
          ],
        );
      },
    );
  }

  BorderRadius _bubbleRadius(BuildContext context) {
    const large = Radius.circular(NexusRadius.lg);
    const small = Radius.circular(NexusRadius.sm);
    const joined = Radius.circular(NexusRadius.xs);
    final incomingGroup = isGroup && !message.isMe && !_isDeletedMessage;
    return BorderRadiusDirectional.only(
      topStart: incomingGroup && groupedWithPrevious ? joined : large,
      topEnd: large,
      bottomStart: message.isMe
          ? large
          : incomingGroup && groupedWithNext
          ? joined
          : small,
      bottomEnd: message.isMe ? small : large,
    ).resolve(Directionality.of(context));
  }

  Widget _mediaTime(Widget child, Widget footer) {
    return Stack(
      children: [
        child,
        PositionedDirectional(
          end: 6,
          bottom: 5,
          child: IgnorePointer(child: footer),
        ),
      ],
    );
  }

  /// Under a captioned photo the media's bottom corners stay nearly square.
  BorderRadius _captionedMediaRadius(BorderRadius r) => r.copyWith(
    bottomLeft: const Radius.circular(NexusRadius.xs),
    bottomRight: const Radius.circular(NexusRadius.xs),
  );

  double _maxWidth(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    return screenWidth >= 900
        ? (message.isMe ? 560.0 : screenWidth * 0.78)
        : screenWidth * 0.74;
  }

  /// The caption under a photo or video, with the time ending its last
  /// line. It wraps to the photo's width instead of widening the bubble.
  Widget _captionBlock(BuildContext context, String caption, Widget footer) {
    return _NoIntrinsicWidth(
      child: Padding(
        key: const ValueKey('bubble-caption'),
        padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 8, 2),
        child: _HighlightedMessageText(
          text: caption,
          meta: footer,
          fill: false,
          searchQuery: searchQuery,
          isActiveMatch: isActiveSearchMatch,
          expanded: isExpanded,
          onExpand: onExpand,
          collapseWidth: _maxWidth(context) - 32,
          style: AppTypography.message(
            message.isMe ? Colors.white : NexusScope.of(context).ink,
          ),
        ),
      ),
    );
  }

  Widget _buildBubbleContent(
    BuildContext context,
    Widget footer,
    bool overlayTime,
    BorderRadius innerRadius,
  ) {
    final children = <Widget>[];
    var footerPlaced = false;

    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      children.addAll([
        const _DeletedMessageContent(),
        // One this phone never received has no known time to show.
        if (!message.isUnseenDeletion) ...[
          const SizedBox(height: 3),
          Align(alignment: AlignmentDirectional.centerEnd, child: footer),
        ],
      ]);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      );
    }

    if (message.isForwarded) {
      children.add(
        Padding(
          padding: overlayTime
              ? const EdgeInsetsDirectional.fromSTEB(8, 4, 8, 4)
              : const EdgeInsets.only(bottom: 3),
          child: _ForwardedLabel(
            // A sticker has no bubble of its own under the words.
            inMyBubble: message.isMe && !_isSticker,
          ),
        ),
      );
    }

    if (message.replyTo != null) {
      // Fills the bubble's width: an Arabic reply under a short quote no
      // longer leaves the quote as a narrow box on one side.
      children.add(
        Row(
          key: const ValueKey('bubble-reply-row'),
          children: [
            Expanded(
              child: _BubbleReplyPreview(
                reply: message.replyTo!,
                isMe: message.isMe,
                onTap: onReplyPreviewTap == null
                    ? null
                    : () => onReplyPreviewTap!.call(message.replyTo!),
              ),
            ),
          ],
        ),
      );
      children.add(const SizedBox(height: 8));
    }

    final attachment = message.attachment;
    final caption = message.isDeleted ? null : messageCaption(message);

    if (_isSticker && attachment != null) {
      children.add(
        _mediaTime(
          _StickerContent(
            attachment: attachment,
            bytes: inlineImageBytes,
            onTap: onDownloadAttachment,
            // WhatsApp flow: tap a sticker to see it with Add / Remove
            // favourites (selection mode keeps tap-to-select).
            onOpen: _canFavouriteSticker && !selectionMode
                ? () => _showStickerSheet(context)
                : null,
          ),
          footer,
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      );
    }

    if (_isVoiceMessage) {
      children.add(
        _VoiceMessageContent(
          message: message,
          isPlaying: isPlayingVoice,
          isPaused: isVoicePaused,
          onTap: onPlayVoice == null ? null : () => onPlayVoice!.call(message),
          positionNotifier: voicePositionNotifier,
          onSeek: onSeekVoice,
          speed: voiceSpeed,
          onSpeed: onVoiceSpeed,
          waveform: voiceWaveform,
          footer: footer,
          avatar: _MessageAvatar(
            path: '',
            photo: photo,
            hidePhoto: hideAvatar,
            name: _senderDisplayName(message),
            seed: message.senderId,
            size: 38,
          ),
        ),
      );
      footerPlaced = true;
    } else if (attachment != null && hasVideoMessageAttachment(message)) {
      children.add(
        _VideoAttachmentCard(
          attachment: attachment,
          onTap: onPlayVideo ?? onDownloadAttachment,
          thumbnail: videoThumbnail,
          downloadProgress: downloadProgress,
          radius: caption == null
              ? innerRadius
              : _captionedMediaRadius(innerRadius),
          footer: caption == null ? footer : null,
        ),
      );
      if (caption != null) {
        children.add(_captionBlock(context, caption, footer));
      }
    } else if (album != null && album!.length > 1) {
      children.add(
        _PhotoAlbumGrid(
          photos: album!,
          bytes: albumImageBytes ?? const [],
          waitsForTap: albumWaitsForTap ?? const [],
          radius: innerRadius,
          footer: footer,
          onOpen: selectionMode ? null : onOpenAlbumPhoto,
        ),
      );
    } else if (attachment != null && _isImageAttachment(attachment)) {
      children.add(
        _ImageAttachmentContent(
          attachment: attachment,
          imageBytes: inlineImageBytes,
          loadFailed: inlineImageFailed,
          waitsForTap: inlineImageWaitsForTap,
          radius: caption == null
              ? innerRadius
              : _captionedMediaRadius(innerRadius),
          footer: caption == null ? footer : null,
          onTap: onDownloadAttachment,
        ),
      );
      if (caption != null) {
        children.add(_captionBlock(context, caption, footer));
      }
    } else if (attachment != null && _isDocumentAttachment(attachment)) {
      children.add(
        _DocumentAttachmentCard(
          attachment: attachment,
          isMe: message.isMe,
          onOpen: onDownloadAttachment,
        ),
      );
    } else if (message.kind == ChatMessageKind.attachment &&
        attachment != null) {
      children.add(
        _AttachmentCard(
          attachment: attachment,
          isMe: message.isMe,
          onDownload: onDownloadAttachment,
        ),
      );
    } else {
      final text = message.text ?? '';

      if (text.trim().isNotEmpty) {
        final content = _HighlightedMessageText(
          text: text,
          // WhatsApp: the time ends the last line when it fits, and stays
          // in the bubble's corner with or without a reply quote.
          meta: attachment == null ? footer : null,
          fill: message.replyTo != null,
          searchQuery: searchQuery,
          isActiveMatch: isActiveSearchMatch,
          expanded: isExpanded,
          onExpand: onExpand,
          collapseWidth: _maxWidth(context) - 32,
          style: AppTypography.message(
            message.isMe ? Colors.white : NexusScope.of(context).ink,
          ),
        );
        // A link's card above the text (as in WhatsApp).
        final previewUrl = attachment == null
            ? _firstPreviewUrl(MessageFormat.of(text).text)
            : null;
        if (previewUrl != null) {
          children.add(
            _LinkPreviewCard(
              key: ValueKey('link-preview-$previewUrl'),
              url: previewUrl,
              isMe: message.isMe,
            ),
          );
        }
        children.add(content);
        if (attachment == null) footerPlaced = true;
      }

      if (attachment != null) {
        if (children.isNotEmpty) {
          children.add(const SizedBox(height: 9));
        }

        children.add(
          _AssetInlineChip(
            attachment: attachment,
            onDownload: onDownloadAttachment,
          ),
        );
      }
    }

    if (caption != null &&
        attachment != null &&
        (_isImageAttachment(attachment) ||
            hasVideoMessageAttachment(message))) {
      footerPlaced = true;
    }
    if (!overlayTime && !footerPlaced) {
      children.addAll([
        const SizedBox(height: 3),
        Align(alignment: AlignmentDirectional.centerEnd, child: footer),
      ]);
    }
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
    // The quote fills the content's width, so size the content to its
    // widest part first (the quote or the message).
    return message.replyTo == null ? column : IntrinsicWidth(child: column);
  }
}

/// Opens the existing confirmation with the delete scopes the caller allows.
void showConversationDeleteChoice(
  BuildContext context, {
  VoidCallback? onDeleteForMe,
  VoidCallback? onDeleteForEveryone,
}) {
  final l10n = context.l10n;
  showNexusSheet<void>(
    context,
    title: l10n.deleteMessage3,
    builder: (sheetContext) {
      VoidCallback? closing(VoidCallback? action) => action == null
          ? null
          : () {
              Navigator.pop(sheetContext);
              action();
            };
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (onDeleteForEveryone != null)
            NexusActRow(
              key: const ValueKey('delete-for-everyone'),
              icon: Icons.delete_forever_outlined,
              title: l10n.deleteForEveryone,
              caption: l10n.removesThisMessageForAllParticipants,
              danger: true,
              onTap: closing(onDeleteForEveryone),
            ),
          NexusActRow(
            key: const ValueKey('delete-for-me'),
            icon: Icons.visibility_off_outlined,
            title: l10n.deleteForMe,
            caption: l10n.deleteForMeBody,
            danger: true,
            onTap: closing(onDeleteForMe),
          ),
          TextButton(
            onPressed: () => Navigator.pop(sheetContext),
            style: TextButton.styleFrom(
              foregroundColor: NexusScope.of(sheetContext).accent,
              minimumSize: const Size(96, 48),
            ),
            child: Text(l10n.cancel),
          ),
        ],
      );
    },
  );
}

bool _isStickerMessage(ChatMessage message) {
  final attachment = message.attachment;
  return attachment != null &&
      !message.isDeleted &&
      message.kind != ChatMessageKind.deleted &&
      (isStickerName(message.text) || isStickerName(attachment.fileName));
}

bool canMakeMessageSticker(ChatMessage message, Uint8List? bytes) {
  final attachment = message.attachment;
  return attachment != null &&
      !message.isDeleted &&
      message.kind != ChatMessageKind.deleted &&
      !_isStickerMessage(message) &&
      _isImageAttachment(attachment) &&
      bytes != null &&
      bytes.isNotEmpty;
}

/// Photos and videos that open in the in-chat media viewer (not stickers,
/// not deleted messages, not documents).
bool isViewableChatMedia(ChatMessage message) {
  final attachment = message.attachment;
  if (attachment == null ||
      message.isDeleted ||
      message.kind == ChatMessageKind.deleted ||
      _isStickerMessage(message)) {
    return false;
  }
  return _isImageAttachment(attachment) ||
      _isVideoAttachment(attachment, message.text);
}

bool hasVideoMessageAttachment(ChatMessage message) {
  final attachment = message.attachment;
  return attachment != null && _isVideoAttachment(attachment, message.text);
}

class _MessageAvatar extends StatelessWidget {
  final String path;
  final Uint8List? photo;
  final bool hidePhoto;
  final String name;
  final String seed;
  final double size;

  const _MessageAvatar({
    required this.path,
    this.photo,
    this.hidePhoto = false,
    this.name = '',
    this.seed = '',
    this.size = 28,
  });

  @override
  Widget build(BuildContext context) {
    if (hidePhoto) {
      return _fallback();
    }

    if (photo != null && photo!.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          photo!,
          width: size,
          height: size,
          // 2x: "cover" crops a landscape photo, so it needs more width.
          cacheWidth: (size * 2 * MediaQuery.devicePixelRatioOf(context))
              .round(),
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _fallback(),
        ),
      );
    }

    if (path.startsWith('http://') || path.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          path,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _fallback(),
        ),
      );
    }

    return _fallback();
  }

  Widget _fallback() {
    return NexusPersonAvatar(
      initials: name.trim().isEmpty ? '?' : nexusInitials(name),
      tone: nexusToneFor(seed.isEmpty ? name : seed),
      size: size,
    );
  }
}

class _SenderMetaLine extends StatelessWidget {
  final ChatMessage message;

  const _SenderMetaLine({required this.message});

  @override
  Widget build(BuildContext context) {
    if (message.isMe) {
      return Text.rich(
        TextSpan(
          children: [
            if (message.senderUsername.isNotEmpty)
              TextSpan(
                text: '${message.senderUsername} ',
                style: const TextStyle(
                  color: nexusInk3OnLight,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            TextSpan(
              text: context.l10n.you,
              style: TextStyle(
                color: nexusInkOnLight,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        textAlign: TextAlign.end,
      );
    }

    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: ConversationMessageBubble._senderDisplayName(message),
            style: TextStyle(
              // The colour of the person's avatar, so names are told apart.
              color: nexusToneColors(
                nexusToneFor(message.senderId),
                NexusScope.of(context),
              ).fg,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (message.senderName.trim().isNotEmpty &&
              message.senderUsername.isNotEmpty)
            TextSpan(
              text: ' ${message.senderUsername}'.trimRight(),
              style: TextStyle(
                color: NexusScope.of(context).ink3,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
      textAlign: TextAlign.start,
    );
    // (sender line is shown for other people only)
  }
}

/// The forward arrow, pointing to the end of the line. Material mirrors
/// the reply arrow in Arabic but not this one, so both pointed right.
class ForwardIcon extends StatelessWidget {
  const ForwardIcon({super.key, this.size, required this.color});

  final double? size;
  final Color color;

  @override
  Widget build(BuildContext context) => Transform.flip(
    flipX: Directionality.of(context) == TextDirection.rtl,
    child: Icon(Icons.shortcut_rounded, size: size, color: color),
  );
}

/// Lets a finger hit the reaction chip a little above and below it (48 in
/// all, over the bubble's edge) without taking more room in the chat.
class _ReactionTouchArea extends SingleChildRenderObjectWidget {
  const _ReactionTouchArea({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReactionTouchArea();
}

class _RenderReactionTouchArea extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final extra = math.max(0.0, 48 - size.height);
    if (position.dx < 0 ||
        position.dx >= size.width ||
        position.dy < -extra ||
        position.dy >= size.height) {
      return false;
    }
    // The chip is drawn 5 higher than its place.
    return child?.hitTest(
          result,
          position: Offset(
            position.dx,
            position.dy.clamp(-4.0, math.max(-4.0, size.height - 6)),
          ),
        ) ??
        false;
  }
}

/// "↪ Forwarded" above a forwarded message, like WhatsApp.
class _ForwardedLabel extends StatelessWidget {
  const _ForwardedLabel({required this.inMyBubble});

  final bool inMyBubble;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final color = inMyBubble ? kMyBubbleInk2 : p.ink3;
    return Row(
      key: const ValueKey('forwarded-label'),
      mainAxisSize: MainAxisSize.min,
      children: [
        ForwardIcon(size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            context.l10n.forwardedLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontStyle: FontStyle.italic,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _BubbleFooter extends StatelessWidget {
  final ChatMessage message;
  final bool readReceiptsEnabled;
  final bool isGroup;
  final bool onMedia;

  /// On a bubble in a colour the user chose, not the app's maroon.
  final bool themed;

  const _BubbleFooter({
    required this.message,
    required this.readReceiptsEnabled,
    required this.isGroup,
    required this.onMedia,
    required this.themed,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final timeLabel = _formatTimestamp(
      context,
      message.createdAt,
      message.seqId == null,
    );
    final outgoing =
        message.isMe &&
        !message.isDeleted &&
        message.kind != ChatMessageKind.deleted;
    final ink = onMedia || outgoing ? Colors.white : p.ink3;
    // Same rule as the Chat List's tick (message_status_tick.dart).
    final tick = messageTickFor(
      message.status,
      isGroup: isGroup,
      readReceiptsEnabled: readReceiptsEnabled,
    );
    // Read is blue here: on the maroon bubble (and the dark pill over media)
    // the app's red would not show, and blue stands apart from the white Sent / Delivered ticks.
    // The pale amber used before was hard to tell from white.
    final statusInk = !tick.isRead
        ? ink
        : (themed || p.isDark) && !onMedia
        ? kReadTickOnTheme
        : kReadTickOnMaroon;

    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (message.isEdited && !message.isDeleted) ...[
          Text(
            context.l10n.editedLabel,
            key: const ValueKey('edited-label'),
            style: TextStyle(
              color: ink,
              fontSize: 12,
              fontStyle: FontStyle.italic,
              height: 1.15,
            ),
          ),
          const SizedBox(width: 4),
        ],
        Text(
          timeLabel,
          style: AppTypography.asMono(
            TextStyle(
              color: ink,
              fontSize: 12,
              // Lighter than the message; a little firmer over a photo.
              fontWeight: onMedia ? FontWeight.w500 : FontWeight.w400,
              height: 1.15,
            ),
          ),
        ),
        if (outgoing) ...[
          const SizedBox(width: 4),
          Icon(
            tick.icon,
            key: const ValueKey('bubble-tick'),
            semanticLabel: tick.label,
            size: 15,
            color: statusInk,
          ),
        ],
      ],
    );
    if (!onMedia) return content;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xBD121015),
        borderRadius: BorderRadius.circular(NexusRadius.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: content,
      ),
    );
  }
}

class _FailureActionLine extends StatelessWidget {
  final ChatMessage message;
  final VoidCallback onRetry;
  final VoidCallback? onDelete;

  const _FailureActionLine({
    required this.message,
    required this.onRetry,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    // 'Upload failed' is definitive — the REST upload itself failed, the
    // server never saw the message. Everything else is a SEND_ACK{FAILED}
    // (or transport failure): per the backend contract that means the send
    // is UNCONFIRMED, not that delivery failed — the server may still have
    // persisted it, and the repair sync may recover the message to SENT.
    final failureText =
        message.attachment?.uploadState == ChatUploadState.failed
        ? context.l10n.uploadFailed
        : context.l10n.notSent;
    final canRetry = message.isEligibleForRetry();
    final canDelete = message.canDeleteUnsentMessage && onDelete != null;

    // With no room for one line, the two buttons go below together.
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          failureText,
          style: TextStyle(
            color: p.danger,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (canRetry || canDelete)
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              if (canRetry)
                _FailureAction(label: context.l10n.retry, onTap: onRetry),
              if (canDelete)
                _FailureAction(label: context.l10n.delete, onTap: onDelete!),
            ],
          ),
      ],
    );
  }
}

/// A small pill with a finger-sized (48 px) touch area around it.
class _FailureAction extends StatelessWidget {
  const _FailureAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(NexusRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: p.soft,
                  borderRadius: BorderRadius.circular(NexusRadius.md),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: p.softInk,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DeletedMessageContent extends StatelessWidget {
  const _DeletedMessageContent();

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.block_rounded, color: p.ink3, size: 15),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            context.l10n.thisMessageWasDeleted,
            style: TextStyle(
              color: p.ink3,
              fontSize: 13,
              fontStyle: FontStyle.italic,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _BubbleReplyPreview extends StatelessWidget {
  final ChatReplyPreview reply;
  final bool isMe;
  final VoidCallback? onTap;

  const _BubbleReplyPreview({
    required this.reply,
    required this.isMe,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final canNavigate = onTap != null && reply.seqId != null;

    final content = Container(
      constraints: const BoxConstraints(minWidth: 160),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
      decoration: BoxDecoration(
        color: isMe
            ? kMyBubbleInset
            : (p.isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : p.soft.withValues(alpha: 0.7)),
        borderRadius: BorderRadius.circular(NexusRadius.sm),
        // Start edge, so the bar sits on the reading side in Arabic too.
        border: BorderDirectional(
          start: BorderSide(
            color: isMe ? NexusPalette.night.accent : p.accent,
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ContentText(
            reply.isMe
                ? context.l10n.you
                : reply.senderName.trim().isEmpty
                ? context.l10n.repliedMessage
                : reply.senderName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isMe ? Colors.white : p.accent,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          ChatPreviewText(
            reply.previewText,
            maxLines: 2,
            style: TextStyle(
              color: isMe ? NexusPalette.night.softInk : p.ink2,
              fontSize: 12,
              height: 1.22,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );

    if (!canNavigate) {
      return content;
    }

    return Semantics(
      button: true,
      label: context.l10n.jumpToRepliedMessage,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(NexusRadius.sm),
        child: content,
      ),
    );
  }
}

/// Where the first search match of the message built under [context] is on
/// the screen, or null.
Rect? searchMatchRect(BuildContext context) {
  Rect? found;
  void visit(Element element) {
    if (found != null) return;
    if (element is StatefulElement) {
      final state = element.state;
      if (state is _HighlightedMessageTextState) {
        found = state._firstMatchRect();
        return;
      }
    }
    element.visitChildren(visit);
  }

  context.visitChildElements(visit);
  return found;
}

class _HighlightedMessageText extends StatefulWidget {
  final String text;
  final String searchQuery;
  final bool isActiveMatch;
  final TextStyle style;

  const _HighlightedMessageText({
    required this.text,
    required this.searchQuery,
    required this.style,
    this.isActiveMatch = false,
    this.meta,
    this.fill = false,
    this.expanded = false,
    this.onExpand,
    this.collapseWidth = 0,
  });

  /// See [ConversationMessageBubble.isExpanded].
  final bool expanded;
  final ValueChanged<double?>? onExpand;

  /// About the width the text gets, to find where its first lines end.
  final double collapseWidth;

  /// Time and ticks, placed at the end of the last line when there is room.
  final Widget? meta;

  /// Take the whole width offered (under a wider reply quote), so the time
  /// stays in the bubble's corner.
  final bool fill;

  @override
  State<_HighlightedMessageText> createState() =>
      _HighlightedMessageTextState();
}

class _HighlightedMessageTextState extends State<_HighlightedMessageText> {
  final List<TapGestureRecognizer> _recognizers = [];

  /// A text of more lines than [_linesBeforeCollapse] shows the first
  /// [_linesShown]: never a "Read more" that hides only a line or two.
  static const _linesBeforeCollapse = 20;
  static const _linesShown = 15;

  MessageFormat _format = MessageFormat.of('');
  String? _formatOf;

  /// The message without the markers of its formatted parts.
  MessageFormat get _shown {
    if (_formatOf != widget.text) {
      _formatOf = widget.text;
      _format = MessageFormat.of(widget.text);
    }
    return _format;
  }

  Object? _cutFor;
  int? _cut;

  /// Where the shown part of a collapsed text ends; null when it is shown
  /// whole.
  int? _collapsedEnd(TextDirection direction) {
    final text = _shown.text;
    if (widget.expanded || widget.onExpand == null || text.length < 40) {
      return null;
    }
    final scaler = MediaQuery.textScalerOf(context);
    final key = (text, widget.collapseWidth, scaler, widget.style);
    if (key != _cutFor) {
      _cutFor = key;
      _cut = null;
      // Enough for the lines counted; the rest need not be laid out.
      final start = text.length > 4000 ? text.substring(0, 4000) : text;
      final painter = _painter(start, direction, widget.collapseWidth);
      final lines = painter.computeLineMetrics();
      if (lines.length > _linesBeforeCollapse) {
        final last = painter.getPositionForOffset(
          Offset(0, lines[_linesShown - 1].baseline),
        );
        final end = painter.getLineBoundary(last).end;
        _cut = text.substring(0, end).trimRight().length;
      }
      painter.dispose();
    }
    final cut = _cut;
    if (cut == null || !widget.isActiveMatch) return cut;
    // The current search result is never hidden.
    final hidden = findSearchMatches(
      text,
      widget.searchQuery,
    ).any((m) => m.end > cut);
    if (!hidden) return cut;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onExpand?.call(null);
    });
    return null;
  }

  TextPainter _painter(String text, TextDirection direction, double width) =>
      TextPainter(
        text: TextSpan(
          style: widget.style,
          children: _highlightedRange(
            text,
            0,
            text.length,
            const [],
            widget.style,
            widget.style,
            parts: _shown.parts,
          ),
        ),
        textDirection: direction,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: math.max(1, width));

  RenderParagraph? get _paragraph {
    final box = context.findRenderObject();
    if (box is RenderParagraph) return box;
    final first = box is RenderTextWithMeta ? box.firstChild : null;
    return first is RenderParagraph ? first : null;
  }

  void _expand() {
    final shown = _paragraph;
    if (shown == null || !shown.hasSize) return;
    final whole = _painter(
      _shown.text,
      shown.textDirection,
      shown.constraints.maxWidth,
    );
    final growth = whole.height - shown.size.height;
    whole.dispose();
    widget.onExpand?.call(growth);
  }

  /// Where the first search match is on the screen.
  Rect? _firstMatchRect() {
    final paragraph = _paragraph;
    final match = findSearchMatches(
      _shown.text,
      widget.searchQuery,
    ).firstOrNull;
    if (paragraph == null || !paragraph.hasSize || match == null) return null;
    final box = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: match.start, extentOffset: match.end),
        )
        .firstOrNull;
    if (box == null) return null;
    return MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      box.toRect(),
    );
  }

  (int?, String, Color)? _builtForMore;
  String? _builtForText;
  String? _builtForQuery;
  bool? _builtForActive;
  List<InlineSpan>? _cachedSpans;

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  List<InlineSpan> _spans(int? end) {
    // Theme accent: the fixed dark maroon was unreadable in dark mode.
    final linkColor = NexusScope.of(context).accent;
    final more = (end, context.l10n.readMore, linkColor);
    if (_cachedSpans != null &&
        _builtForMore == more &&
        _builtForText == widget.text &&
        _builtForQuery == widget.searchQuery &&
        _builtForActive == widget.isActiveMatch) {
      return _cachedSpans!;
    }

    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();

    final spans = _buildMessageSpans(
      text: _shown.text,
      parts: _shown.parts,
      searchQuery: widget.searchQuery,
      isActiveMatch: widget.isActiveMatch,
      baseStyle: widget.style,
      onTapUrl: _launchUrl,
      recognizers: _recognizers,
      linkColor: linkColor,
      end: end,
    );
    if (end != null) {
      final open = TapGestureRecognizer()..onTap = _expand;
      _recognizers.add(open);
      spans.addAll([
        const TextSpan(text: '…\n'),
        TextSpan(
          text: more.$2,
          style: TextStyle(
            color: widget.style.color == Colors.white
                ? Colors.white
                : linkColor,
            fontWeight: FontWeight.w700,
          ),
          recognizer: open,
        ),
      ]);
    }

    _builtForMore = more;
    _builtForText = widget.text;
    _builtForQuery = widget.searchQuery;
    _builtForActive = widget.isActiveMatch;
    _cachedSpans = spans;

    return spans;
  }

  Future<void> _launchUrl(String url) async {
    var opened = false;

    try {
      final uri = Uri.tryParse(url);
      if (uri != null) {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('CHAT_DIAG: failed to open link "$url": $e');
      opened = false;
    }

    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.couldNotOpenTheLink),
          behavior: SnackBarBehavior.floating,
          backgroundColor: kChatAccentColor,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Each message keeps its own direction: Arabic with English words
    // reads right-to-left even in the English app (and the reverse).
    final direction = contentDirection(context, _shown.text);
    final end = _collapsedEnd(direction);
    final span = TextSpan(style: widget.style, children: _spans(end));
    final mine = widget.style.color == Colors.white;
    final blocks = [
      for (final block in _shown.blocks)
        if (end == null || block.start < end)
          TextBlockMark(
            block.start,
            end == null ? block.end : math.min(block.end, end),
            block.format == TextFormat.codeBlock
                ? messageCodeBackground(widget.style)
                : mine
                ? NexusPalette.night.accent
                : NexusScope.of(context).accent,
            bar: block.format == TextFormat.quote,
          ),
    ];
    final meta =
        widget.meta ?? (blocks.isEmpty ? null : const SizedBox.shrink());
    if (meta != null) {
      return TextWithMeta(
        text: span,
        textDirection: direction,
        textScaler: MediaQuery.textScalerOf(context),
        meta: meta,
        fill: widget.fill,
        gap: widget.meta == null ? 0 : 8,
        blocks: blocks,
      );
    }
    return RichText(
      textDirection: direction,
      textScaler: MediaQuery.textScalerOf(context),
      text: span,
    );
  }
}

/// Same frame for placeholder and photo, even when an old asset has no dimensions.
Size chatPhotoFrameSize(double availableWidth, int? width, int? height) {
  final maxWidth = availableWidth.clamp(1.0, 360.0).toDouble();
  final ratio = width != null && height != null && width > 0 && height > 0
      ? width / height
      : 220 / 145;
  return Size(maxWidth, (maxWidth / ratio).clamp(120.0, 360.0).toDouble());
}

class _ImageAttachmentContent extends StatefulWidget {
  final ChatAttachment attachment;
  final Uint8List? imageBytes;
  final BorderRadius radius;
  final Widget? footer;
  final bool loadFailed;
  final bool waitsForTap;
  final VoidCallback? onTap;

  const _ImageAttachmentContent({
    required this.attachment,
    required this.imageBytes,
    required this.radius,
    this.footer,
    this.loadFailed = false,
    this.waitsForTap = false,
    this.onTap,
  });

  @override
  State<_ImageAttachmentContent> createState() =>
      _ImageAttachmentContentState();
}

class _ImageAttachmentContentState extends State<_ImageAttachmentContent> {
  late int? _width = widget.attachment.pixelWidth;
  late int? _height = widget.attachment.pixelHeight;

  /// A photo on screen never changes its frame; one still waiting takes its
  /// size when the server tells it, before the picture itself arrives.
  @override
  void didUpdateWidget(_ImageAttachmentContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageBytes == null && (_width ?? 0) <= 0) {
      _width = widget.attachment.pixelWidth;
      _height = widget.attachment.pixelHeight;
    }
  }

  @override
  Widget build(BuildContext context) {
    final attachment = widget.attachment;
    final imageBytes = widget.imageBytes;
    final onTap = widget.onTap;
    final uploading = attachment.uploadState == ChatUploadState.uploading;
    final failed =
        widget.loadFailed || attachment.uploadState == ChatUploadState.failed;
    final viewport = MediaQuery.sizeOf(context).width;
    // Bubble padding and the group-avatar gutter are accounted for by its parent.
    final frame = chatPhotoFrameSize(viewport * .68 - 28, _width, _height);
    Widget placeholder({bool corrupt = false}) =>
        !corrupt && !failed && !uploading && widget.waitsForTap
        ? _TapToDownload(
            key: const ValueKey('photo-tap-to-download'),
            sizeBytes: attachment.sizeBytes,
          )
        : ColoredBox(
            color: NexusScope.of(context).glassMid,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    failed ? Icons.broken_image_outlined : Icons.image_outlined,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    (failed || corrupt)
                        ? context.l10n.photoUnavailableTapToRetry
                        : uploading
                        ? context.l10n.preparingPhoto
                        : context.l10n.loadingPhoto,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
    return InkWell(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: widget.radius,
        child: SizedBox(
          width: frame.width,
          height: frame.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Read out with the time and the tap. No image flag: the picture
              // has it, and twice would split them into separate items.
              Semantics(label: context.l10n.previewPhoto),
              if (imageBytes != null && imageBytes.isNotEmpty)
                Image.memory(
                  imageBytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  cacheWidth:
                      (frame.width * MediaQuery.devicePixelRatioOf(context))
                          .round(),
                  errorBuilder: (_, _, _) => placeholder(corrupt: true),
                )
              else
                placeholder(),
              if (widget.footer != null)
                PositionedDirectional(
                  bottom: uploading || failed ? 34 : 6,
                  end: 6,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: widget.footer!,
                  ),
                ),
              if (uploading || failed)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _AttachmentProgressLine(
                    isUploading: uploading,
                    isFailed: failed,
                    progress: attachment.uploadProgress,
                    failedLabel: context.l10n.photoUploadFailed,
                    uploadingLabel: context.l10n.uploadingPhoto,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentAttachmentCard extends StatelessWidget {
  final ChatAttachment attachment;
  final bool isMe;
  final VoidCallback? onOpen;

  const _DocumentAttachmentCard({
    required this.attachment,
    required this.isMe,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final isUploading = attachment.uploadState == ChatUploadState.uploading;
    final isFailed = attachment.uploadState == ChatUploadState.failed;
    final isPdf = _isPdfAttachment(attachment);
    final p = NexusScope.of(context);
    final ink = isMe ? Colors.white : p.ink;
    final muted = isMe ? kMyBubbleInk2 : p.ink2;

    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(NexusRadius.md),
      child: Container(
        width: 220,
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isMe ? Colors.white.withValues(alpha: .14) : p.soft,
                    borderRadius: BorderRadius.circular(NexusRadius.sm),
                  ),
                  child: Icon(
                    isPdf
                        ? Icons.picture_as_pdf_rounded
                        : Icons.insert_drive_file_outlined,
                    color: isMe ? Colors.white : p.accent,
                    size: 23,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FileNameText(
                        _displayAttachmentName(attachment),
                        maxLines: 2,
                        style: TextStyle(
                          color: ink,
                          fontSize: 13,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _documentMetaLabel(context, attachment),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.open_in_new_rounded, color: muted, size: 17),
              ],
            ),
            if (isUploading || isFailed)
              _AttachmentProgressLine(
                isUploading: isUploading,
                isFailed: isFailed,
                progress: attachment.uploadProgress,
                failedLabel: context.l10n.documentUploadFailed,
                uploadingLabel: context.l10n.uploadingDocument,
              ),
          ],
        ),
      ),
    );
  }
}

class _AssetInlineChip extends StatelessWidget {
  final ChatAttachment attachment;
  final VoidCallback? onDownload;

  const _AssetInlineChip({required this.attachment, this.onDownload});

  @override
  Widget build(BuildContext context) {
    final assetLabel = attachment.assetId.isNotEmpty
        ? '[Asset: #${attachment.assetId}]'
        : _displayAttachmentName(attachment);

    return InkWell(
      onTap: onDownload,
      borderRadius: BorderRadius.circular(NexusRadius.sm),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .85),
          borderRadius: BorderRadius.circular(NexusRadius.full),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.attachment_rounded,
              size: 14,
              color: nexusInk2OnLight,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                assetLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: nexusInk2OnLight,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.download_rounded,
              size: 14,
              color: nexusInk2OnLight,
            ),
          ],
        ),
      ),
    );
  }
}

class _AttachmentCard extends StatelessWidget {
  final ChatAttachment attachment;
  final bool isMe;
  final VoidCallback? onDownload;

  const _AttachmentCard({
    required this.attachment,
    required this.isMe,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final isUploading = attachment.uploadState == ChatUploadState.uploading;
    final isFailed = attachment.uploadState == ChatUploadState.failed;

    return InkWell(
      onTap: onDownload,
      borderRadius: BorderRadius.circular(NexusRadius.sm),
      child: Container(
        width: 188,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: isMe ? .92 : .85),
          borderRadius: BorderRadius.circular(NexusRadius.sm),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.insert_drive_file_outlined,
                  color: nexusInk2OnLight,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FileNameText(
                    _displayAttachmentName(attachment),
                    style: const TextStyle(
                      color: nexusInk2OnLight,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (attachment.readableSize.isNotEmpty) ...[
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 30),
                child: Text(
                  sizeForDisplay(context, attachment.readableSize),
                  style: const TextStyle(
                    color: nexusInk3OnLight,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
            if (isUploading || isFailed)
              _AttachmentProgressLine(
                isUploading: isUploading,
                isFailed: isFailed,
                progress: attachment.uploadProgress,
                failedLabel: context.l10n.uploadFailed,
                uploadingLabel: context.l10n.uploadingEllipsis,
              ),
          ],
        ),
      ),
    );
  }
}

class _AttachmentProgressLine extends StatelessWidget {
  final bool isUploading;
  final bool isFailed;
  final double progress;
  final String uploadingLabel;
  final String failedLabel;

  const _AttachmentProgressLine({
    required this.isUploading,
    required this.isFailed,
    required this.progress,
    required this.uploadingLabel,
    required this.failedLabel,
  });

  @override
  Widget build(BuildContext context) {
    final safeProgress = progress.clamp(0.0, 1.0).toDouble();

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(NexusRadius.xs),
            child: LinearProgressIndicator(
              value: isFailed
                  ? 0
                  : safeProgress > 0
                  ? safeProgress
                  : null,
              minHeight: 4,
              backgroundColor: nexusTrackOnLight,
              valueColor: AlwaysStoppedAnimation<Color>(
                isFailed ? kChatAccentColor : nexusInk3OnLight,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            isFailed ? failedLabel : uploadingLabel,
            style: TextStyle(
              color: isFailed ? kChatAccentColor : nexusInk3OnLight,
              fontSize: 12,
              fontWeight: isFailed ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _VoiceMessageContent extends StatefulWidget {
  final ChatMessage message;
  final bool isPlaying;
  final bool isPaused;
  final VoidCallback? onTap;
  final ValueNotifier<Duration>? positionNotifier;
  final ValueChanged<Duration>? onSeek;
  final double speed;
  final VoidCallback? onSpeed;
  final List<double>? waveform;
  final Widget avatar;
  final Widget footer;

  const _VoiceMessageContent({
    required this.message,
    required this.isPlaying,
    this.isPaused = false,
    required this.onTap,
    this.positionNotifier,
    this.onSeek,
    this.speed = 1.0,
    this.onSpeed,
    this.waveform,
    required this.avatar,
    required this.footer,
  });

  @override
  State<_VoiceMessageContent> createState() => _VoiceMessageContentState();
}

class _VoiceMessageContentState extends State<_VoiceMessageContent> {
  double? _dragMilliseconds;

  @override
  void didUpdateWidget(covariant _VoiceMessageContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!widget.isPlaying && !widget.isPaused) && _dragMilliseconds != null) {
      _dragMilliseconds = null;
    }
  }

  String get _speedLabel {
    final speed = widget.speed;
    return speed == speed.roundToDouble() ? '${speed.toInt()}×' : '$speed×';
  }

  Widget _speedButton(bool outgoing) {
    final palette = NexusScope.of(context);
    return Tooltip(
      message: context.l10n.playbackSpeed(_speedLabel),
      child: TextButton(
        onPressed: widget.onSpeed,
        style: TextButton.styleFrom(
          foregroundColor: outgoing ? Colors.white : palette.ink,
          backgroundColor: outgoing
              ? Colors.white.withValues(alpha: .20)
              : palette.accent.withValues(alpha: .13),
          padding: const EdgeInsets.symmetric(horizontal: 3),
          textStyle: AppTypography.asSans(
            const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(_speedLabel)),
      ),
    );
  }

  Widget _buildWaveform({
    required BuildContext context,
    required double progressFraction,
    required bool isActive,
    required bool canPlay,
    required bool canSeek,
    required double totalMs,
    required double waveformWidth,
  }) {
    if (waveformWidth <= 0) return const SizedBox.shrink();
    const waveformHeight = 26.0;
    final thumbRadius = (waveformWidth / 2).clamp(0.0, 4.25);
    final clampedFraction = progressFraction.clamp(0.0, 1.0);
    final onMaroon = widget.message.isMe;
    final p = NexusScope.of(context);
    final waveform = widget.waveform;
    final hasWaveform = waveform != null && waveform.isNotEmpty;
    final activeColor = canPlay
        ? (onMaroon ? Colors.white : p.accent)
        : nexusInk3OnLight;
    final inactiveColor = onMaroon
        ? Colors.white.withValues(alpha: .35)
        : p.accent.withValues(alpha: .44);
    final thumbColor = canPlay
        ? (onMaroon ? Colors.white : p.accent)
        : nexusInk3OnLight;

    final thumbX =
        (clampedFraction * (waveformWidth - thumbRadius * 2)) + thumbRadius;

    final waveformWidget = SizedBox(
      width: waveformWidth,
      height: waveformHeight,
      child: Stack(
        key: const ValueKey('voice-waveform'),
        alignment: Alignment.centerLeft,
        children: [
          if (hasWaveform)
            Row(
              textDirection: TextDirection.ltr,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < waveform.length; i++)
                  Container(
                    width: (waveformWidth / (waveform.length * 1.75)).clamp(
                      0.0,
                      2.5,
                    ),
                    height: 2 + waveform[i].clamp(0.0, 1.0) * 22,
                    decoration: BoxDecoration(
                      color:
                          isActive &&
                              (i + .5) / waveform.length <= clampedFraction
                          ? activeColor
                          : inactiveColor,
                      borderRadius: BorderRadius.circular(NexusRadius.xs),
                    ),
                  ),
              ],
            ),
          if (isActive)
            Positioned(
              left: thumbX - thumbRadius,
              top: (waveformHeight / 2) - thumbRadius,
              child: Container(
                width: thumbRadius * 2,
                height: thumbRadius * 2,
                decoration: BoxDecoration(
                  color: thumbColor,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 2.0,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
            )
          else if (hasWaveform)
            Positioned(
              left: 0,
              top: (waveformHeight / 2) - thumbRadius,
              child: Container(
                width: thumbRadius * 2,
                height: thumbRadius * 2,
                decoration: BoxDecoration(
                  color: onMaroon
                      ? Colors.white.withValues(alpha: .6)
                      : const Color(0xFFE7C3CA),
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );

    if (!canSeek) {
      return waveformWidget;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) {
        final fraction = (details.localPosition.dx / waveformWidth).clamp(
          0.0,
          1.0,
        );
        final targetMs = (fraction * totalMs).round();
        widget.onSeek?.call(Duration(milliseconds: targetMs));
      },
      onHorizontalDragStart: (details) {
        final fraction = (details.localPosition.dx / waveformWidth).clamp(
          0.0,
          1.0,
        );
        setState(() {
          _dragMilliseconds = fraction * totalMs;
        });
      },
      onHorizontalDragUpdate: (details) {
        final fraction = (details.localPosition.dx / waveformWidth).clamp(
          0.0,
          1.0,
        );
        setState(() {
          _dragMilliseconds = fraction * totalMs;
        });
      },
      onHorizontalDragEnd: (details) {
        if (_dragMilliseconds != null) {
          widget.onSeek?.call(
            Duration(milliseconds: _dragMilliseconds!.round()),
          );
        }
        setState(() {
          _dragMilliseconds = null;
        });
      },
      onHorizontalDragCancel: () {
        setState(() {
          _dragMilliseconds = null;
        });
      },
      child: waveformWidget,
    );
  }

  @override
  Widget build(BuildContext context) {
    final attachment = widget.message.attachment;
    final totalDuration = attachment?.duration;
    final totalMs = totalDuration?.inMilliseconds.toDouble() ?? 0.0;
    // Unknown until the note is on the phone; "0:00" looked like an empty one.
    final totalDurationLabel = totalMs > 0 ? attachment!.readableDuration : '';

    final uploadState = attachment?.uploadState ?? ChatUploadState.none;
    final isUploading = uploadState == ChatUploadState.uploading;
    final isFailed = uploadState == ChatUploadState.failed;
    // Your own note plays from the phone's copy while it is still sending,
    // as on WhatsApp.
    final onDevice =
        attachment?.assetId.trim().startsWith('local_file:') ?? false;
    final canPlay =
        (onDevice || (!isUploading && !isFailed)) && widget.onTap != null;

    final isActive = canPlay && (widget.isPlaying || widget.isPaused);
    final canSeek = isActive && totalMs > 0.0 && widget.onSeek != null;

    final progress = (attachment?.uploadProgress ?? 0)
        .clamp(0.0, 1.0)
        .toDouble();

    Widget waveformFor(Duration position) {
      final positionMs =
          _dragMilliseconds ?? position.inMilliseconds.toDouble();
      final fraction = totalMs > 0
          ? (positionMs / totalMs).clamp(0.0, 1.0)
          : 0.0;
      return LayoutBuilder(
        builder: (context, constraints) => _buildWaveform(
          context: context,
          progressFraction: fraction,
          isActive: isActive,
          canPlay: canPlay,
          canSeek: canSeek,
          totalMs: totalMs,
          waveformWidth: constraints.maxWidth,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            InkWell(
              onTap: canPlay ? widget.onTap : null,
              borderRadius: BorderRadius.circular(NexusRadius.lg),
              child: SizedBox.square(
                dimension: 48,
                child: Icon(
                  widget.isPlaying
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_fill,
                  semanticLabel: widget.isPlaying
                      ? context.l10n.pauseVoiceMessage
                      : context.l10n.playVoiceMessage,
                  color: canPlay
                      ? (widget.message.isMe
                            ? Colors.white
                            : NexusScope.of(context).accent)
                      : NexusScope.of(context).ink3,
                  size: 36,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: isActive && widget.positionNotifier != null
                  ? ValueListenableBuilder<Duration>(
                      valueListenable: widget.positionNotifier!,
                      builder: (context, position, _) => waveformFor(position),
                    )
                  : waveformFor(Duration.zero),
            ),
            const SizedBox(width: 6),
            SizedBox.square(
              key: const ValueKey('voice-avatar-or-speed'),
              dimension: 48,
              child: isActive && widget.onSpeed != null
                  ? _speedButton(widget.message.isMe)
                  : Center(child: ExcludeSemantics(child: widget.avatar)),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 54),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 2,
            children: [
              Text(
                totalDurationLabel,
                style: TextStyle(
                  color: widget.message.isMe
                      ? Colors.white
                      : NexusScope.of(context).ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              widget.footer,
            ],
          ),
        ),
        if (isUploading || isFailed) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(NexusRadius.xs),
            child: LinearProgressIndicator(
              value: isFailed
                  ? 0
                  : progress > 0
                  ? progress
                  : null,
              minHeight: 4,
              backgroundColor: nexusTrackOnLight,
              valueColor: AlwaysStoppedAnimation<Color>(
                isFailed ? kChatAccentColor : nexusInk3OnLight,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            isFailed
                ? context.l10n.voiceUploadFailed
                : context.l10n.preparingVoiceUpload,
            style: TextStyle(
              color: isFailed ? kChatAccentColor : nexusInk3OnLight,
              fontSize: 12,
              fontWeight: isFailed ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}

String _formatTimestamp(
  BuildContext context,
  DateTime timestamp,
  bool isLocalOnly,
) {
  final difference = DateTime.now().difference(timestamp);
  if (isLocalOnly && !difference.isNegative && difference.inMinutes < 10) {
    return context.l10n.timeJustNow;
  }
  return MaterialLocalizations.of(context).formatTimeOfDay(
    TimeOfDay.fromDateTime(timestamp.toLocal()),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
}

/// Matches http(s):// URLs and schemeless www. URLs up to the next
/// whitespace. Trailing punctuation is trimmed separately below, so this
/// pattern is intentionally greedy.
final RegExp _urlPattern = RegExp(
  r'((https?:\/\/)|(www\.))[^\s]+',
  caseSensitive: false,
);

class _UrlMatch {
  final int start;
  final int end;
  final String url;
  final String launchUrl;

  const _UrlMatch({
    required this.start,
    required this.end,
    required this.url,
    required this.launchUrl,
  });
}

/// Finds URL occurrences in [text], trimming trailing punctuation
/// (sentence periods, commas, closing quotes/brackets, etc.) that is
/// almost certainly not part of the URL. A trailing ')' is only trimmed
/// when it isn't balanced by an earlier '(' within the same match, so
/// URLs that legitimately contain a parenthesis are left intact.
List<_UrlMatch> _findUrlMatches(String text) {
  final matches = <_UrlMatch>[];

  for (final match in _urlPattern.allMatches(text)) {
    var end = match.end;
    var raw = text.substring(match.start, end);

    const trailingChars = '.,!?;:\'"“”‘’)]}>';

    while (raw.isNotEmpty && trailingChars.contains(raw[raw.length - 1])) {
      if (raw[raw.length - 1] == ')') {
        final opens = '('.allMatches(raw).length;
        final closes = ')'.allMatches(raw).length;
        if (opens >= closes) break;
      }
      raw = raw.substring(0, raw.length - 1);
      end--;
    }

    if (raw.isEmpty) continue;

    final launch = raw.toLowerCase().startsWith('www.') ? 'https://$raw' : raw;

    matches.add(
      _UrlMatch(start: match.start, end: end, url: raw, launchUrl: launch),
    );
  }

  return matches;
}

/// Builds spans for [text]: URL substrings become tappable, underlined
/// links; everything else goes through the existing search-highlight
/// logic unchanged. [recognizers] collects the created recognizers so the
/// caller can dispose them.
List<InlineSpan> _buildMessageSpans({
  required String text,
  required String searchQuery,
  required TextStyle baseStyle,
  required void Function(String url) onTapUrl,
  required List<TapGestureRecognizer> recognizers,
  List<FormattedPart> parts = const [],
  bool isActiveMatch = false,
  Color linkColor = kChatAccentColor,
  int? end,
}) {
  // Only text[0, end) is shown; links and matches come from the whole text.
  final shown = end ?? text.length;
  // Matches are found once over the whole message (the same rule as the
  // search count), then applied to every segment, links included — so what
  // is highlighted is exactly what was counted, even across a link.
  final matches = findSearchMatches(text, searchQuery);
  final highlight = _searchHighlightStyle(isActiveMatch);
  final urlMatches = [
    for (final m in _findUrlMatches(text))
      if (m.start < shown) m,
  ];

  if (urlMatches.isEmpty) {
    return _highlightedRange(
      text,
      0,
      shown,
      matches,
      baseStyle,
      highlight,
      parts: parts,
    );
  }

  final spans = <InlineSpan>[];
  var cursor = 0;

  for (final match in urlMatches) {
    if (match.start > cursor) {
      spans.addAll(
        _highlightedRange(
          text,
          cursor,
          match.start,
          matches,
          baseStyle,
          highlight,
          parts: parts,
        ),
      );
    }

    final recognizer = TapGestureRecognizer()
      ..onTap = () => onTapUrl(match.launchUrl);
    recognizers.add(recognizer);

    final linkStyle = baseStyle.copyWith(
      color: baseStyle.color == Colors.white ? Colors.white : linkColor,
      decoration: TextDecoration.underline,
      decorationColor: baseStyle.color == Colors.white
          ? Colors.white
          : linkColor,
    );

    spans.addAll(
      _highlightedRange(
        text,
        match.start,
        math.min(match.end, shown),
        matches,
        linkStyle,
        highlight,
        parts: parts,
        recognizer: recognizer,
      ),
    );

    cursor = match.end;
  }

  if (cursor < shown) {
    spans.addAll(
      _highlightedRange(
        text,
        cursor,
        shown,
        matches,
        baseStyle,
        highlight,
        parts: parts,
      ),
    );
  }

  return spans;
}

/// Search-match colours: light yellow for every result, a stronger amber for
/// the current one (the result the ↑/↓ arrows are on).
TextStyle _searchHighlightStyle(bool isActiveMatch) => TextStyle(
  backgroundColor: isActiveMatch
      ? const Color(0xFFFFB020)
      : const Color(0xFFFFE08A),
  color: nexusInkOnLight,
  fontWeight: FontWeight.w700,
);

/// Spans for text[from, to): parts inside [matches] get [highlight] merged
/// over [style], and [parts] get their formats. Offsets are the full message's,
/// so a match that crosses a segment boundary is still highlighted on both
/// sides.
List<InlineSpan> _highlightedRange(
  String text,
  int from,
  int to,
  List<({int start, int end})> matches,
  TextStyle style,
  TextStyle highlight, {
  TapGestureRecognizer? recognizer,
  List<FormattedPart> parts = const [],
}) {
  final spans = <InlineSpan>[];
  final base = style;
  var cursor = from;

  void add(int start, int end, TextStyle? style) {
    void span(int start, int end, TextStyle? style) {
      if (start >= end) return;
      spans.add(
        TextSpan(
          text: text.substring(start, end),
          style: style,
          recognizer: recognizer,
        ),
      );
    }

    var at = start;
    for (final part in parts) {
      if (part.end <= at) continue;
      if (part.start >= end) break;
      final partFrom = math.max(part.start, at);
      final partTo = math.min(part.end, end);
      span(at, partFrom, style);
      span(partFrom, partTo, formattedMessageStyle(part, base, style));
      at = partTo;
    }
    span(at, end, style);
  }

  for (final match in matches) {
    if (match.end <= from) continue;
    if (match.start >= to) break;

    final start = match.start < from ? from : match.start;
    final end = match.end > to ? to : match.end;

    if (start > cursor) {
      add(cursor, start, recognizer == null ? null : style);
    }
    add(start, end, style.merge(highlight));
    cursor = end;
  }

  if (cursor < to) {
    add(cursor, to, recognizer == null ? null : style);
  }

  return spans;
}

bool _isImageAttachment(ChatAttachment attachment) {
  final mime = attachment.mimeType.toLowerCase().trim();
  final ext = _extensionOf(attachment.fileName);

  if (mime.startsWith('image/')) return true;

  return const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(ext);
}

bool _isPdfAttachment(ChatAttachment attachment) {
  final mime = attachment.mimeType.toLowerCase().trim();
  final ext = _extensionOf(attachment.fileName);

  return mime == 'application/pdf' || ext == 'pdf';
}

bool _isDocumentAttachment(ChatAttachment attachment) {
  if (_isPdfAttachment(attachment)) return true;

  final mime = attachment.mimeType.toLowerCase().trim();
  final ext = _extensionOf(attachment.fileName);

  if (mime.contains('wordprocessingml')) return true;
  if (mime.contains('spreadsheetml')) return true;
  if (mime.contains('presentationml')) return true;
  if (mime == 'application/msword') return true;
  if (mime == 'application/vnd.ms-excel') return true;
  if (mime == 'application/vnd.ms-powerpoint') return true;
  if (mime.startsWith('text/')) return true;

  return const {
    'doc',
    'docx',
    'xls',
    'xlsx',
    'ppt',
    'pptx',
    'txt',
    'csv',
    'md',
    'json',
    'xml',
    'html',
    'css',
    'js',
    'ts',
    'py',
    'go',
    'java',
    'c',
    'cpp',
    'cs',
    'rb',
    'php',
    'sql',
    'zip',
    'tar',
    'gz',
  }.contains(ext);
}

bool _isVoiceOrAudioAttachment(ChatAttachment attachment) {
  final mime = attachment.mimeType.toLowerCase().trim();
  final ext = _extensionOf(attachment.fileName);

  if (mime.startsWith('audio/')) return true;
  if (mime.contains('voice')) return true;

  return const {
    'm4a',
    'mp3',
    'wav',
    'aac',
    'ogg',
    'opus',
    'flac',
    'amr',
  }.contains(ext);
}

String _extensionOf(String fileName) {
  final text = fileName.trim().toLowerCase();

  if (!text.contains('.')) return '';

  final ext = text.split('.').last.trim();

  if (ext.contains('/') || ext.contains('\\')) return '';

  return ext;
}

String _displayAttachmentName(ChatAttachment attachment) {
  final name = attachment.fileName.trim();

  if (name.isNotEmpty && name != attachment.assetId) {
    return name;
  }

  final assetId = attachment.assetId.trim();

  if (assetId.isNotEmpty) {
    return assetId;
  }

  return currentL10n().attachment;
}

String _documentMetaLabel(BuildContext context, ChatAttachment attachment) {
  final parts = <String>[];

  if (_isPdfAttachment(attachment)) {
    parts.add('PDF');
  } else {
    parts.add(context.l10n.attachDocument);
  }

  if (attachment.readableSize.isNotEmpty) {
    parts.add(sizeForDisplay(context, attachment.readableSize));
  }

  return parts.join(' • ');
}

const Set<String> _kVideoExtensions = {
  'mp4',
  'm4v',
  'mov',
  'webm',
  'avi',
  'mkv',
  '3gp',
};

/// A video attachment: by mime type, by the attachment file name, or by the
/// message text (this app sends the file name as the message text).
bool _isVideoAttachment(ChatAttachment attachment, String? text) {
  final mime = attachment.mimeType.toLowerCase().trim();
  if (mime.startsWith('video/')) return true;
  if (_kVideoExtensions.contains(_extensionOf(attachment.fileName))) {
    return true;
  }
  final t = (text ?? '').trim();
  if (t.isEmpty || t.contains(' ')) return false;
  return _kVideoExtensions.contains(_extensionOf(t));
}

/// Video bubble: a dark 16:9 card with a big play button; tapping opens the
/// in-app player.
class _VideoAttachmentCard extends StatelessWidget {
  final ChatAttachment attachment;
  final BorderRadius radius;
  final Uint8List? thumbnail;
  final Widget? footer;
  final VoidCallback? onTap;
  final ChatDownloadProgress? downloadProgress;

  const _VideoAttachmentCard({
    required this.attachment,
    required this.radius,
    required this.thumbnail,
    this.footer,
    this.onTap,
    this.downloadProgress,
  });

  @override
  Widget build(BuildContext context) {
    final progress = downloadProgress;
    if (progress == null) return _build(context, null);
    return ListenableBuilder(
      listenable: progress,
      builder: (context, _) => _build(context, progress.of(attachment.assetId)),
    );
  }

  Widget _build(BuildContext context, DownloadProgress? downloading) {
    final isUploading = attachment.uploadState == ChatUploadState.uploading;
    final isFailed = attachment.uploadState == ChatUploadState.failed;
    final isDownloading = downloading != null && !isUploading;
    final duration = attachment.duration;
    final size = attachment.readableSize;
    final meta = isDownloading
        ? sizeForDisplay(context, downloading.label)
        : [
            if (duration != null && duration > Duration.zero)
              '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}',
            if (size.isNotEmpty) sizeForDisplay(context, size),
          ].join(' · ');

    return InkWell(
      onTap: isUploading ? null : onTap,
      borderRadius: radius,
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: 230,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 16 / 10,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF2A1520), Color(0xFF120A10)],
                    ),
                  ),
                  child: Stack(
                    children: [
                      // The chip below says it when there is nothing else.
                      if (meta.isNotEmpty)
                        Positioned.fill(
                          child: Semantics(label: context.l10n.video),
                        ),
                      if (thumbnail != null)
                        Positioned.fill(
                          child: Image.memory(
                            thumbnail!,
                            fit: BoxFit.cover,
                            cacheWidth: 360,
                            excludeFromSemantics: true,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      if (footer != null)
                        PositionedDirectional(
                          end: 6,
                          bottom: 6,
                          child: footer!,
                        ),
                      if (thumbnail == null)
                        Positioned(
                          right: -18,
                          top: -18,
                          child: Container(
                            width: 90,
                            height: 90,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(
                                0xFFE0466A,
                              ).withValues(alpha: .18),
                            ),
                          ),
                        ),
                      Center(
                        child: Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: .18),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: .5),
                              width: 1.5,
                            ),
                          ),
                          child: isDownloading
                              ? Stack(
                                  key: const ValueKey('video-download-ring'),
                                  alignment: Alignment.center,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: SizedBox.expand(
                                        child: CircularProgressIndicator(
                                          // Null (spinning) until the size
                                          // is known.
                                          value: downloading.fraction,
                                          strokeWidth: 3,
                                          color: Colors.white,
                                          backgroundColor: Colors.white
                                              .withValues(alpha: .25),
                                        ),
                                      ),
                                    ),
                                    const Icon(
                                      Icons.arrow_downward_rounded,
                                      color: Colors.white,
                                      size: 24,
                                    ),
                                  ],
                                )
                              : isUploading
                              ? const Padding(
                                  padding: EdgeInsets.all(15),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  isFailed
                                      ? Icons.error_outline_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 32,
                                ),
                        ),
                      ),
                      PositionedDirectional(
                        start: 6,
                        top: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xBD121015),
                            borderRadius: BorderRadius.circular(NexusRadius.sm),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 3,
                            ),
                            child: Text(
                              meta.isEmpty ? context.l10n.video : meta,
                              key: const ValueKey('video-meta-chip'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (isUploading || isFailed)
                _AttachmentProgressLine(
                  isUploading: isUploading,
                  isFailed: isFailed,
                  progress: attachment.uploadProgress,
                  failedLabel: context.l10n.videoUploadFailed,
                  uploadingLabel: context.l10n.uploadingVideo,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sticker message: the image itself, no bubble (WhatsApp style).
class _StickerContent extends StatelessWidget {
  final ChatAttachment attachment;
  final Uint8List? bytes;

  /// Download (while the sticker's image isn't here yet).
  final VoidCallback? onTap;

  /// Open the favourites sheet (once the image is here).
  final VoidCallback? onOpen;

  const _StickerContent({
    required this.attachment,
    required this.bytes,
    this.onTap,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final uploading = attachment.uploadState == ChatUploadState.uploading;
    final failed = attachment.uploadState == ChatUploadState.failed;
    const size = 150.0;

    Widget body;
    if (bytes != null && bytes!.isNotEmpty) {
      body = Image.memory(
        bytes!,
        width: size,
        height: size,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => _placeholder(p),
      );
    } else {
      body = _placeholder(p);
    }

    return GestureDetector(
      onTap: bytes == null ? onTap : onOpen,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: Semantics(label: context.l10n.sticker),
            ),
            Opacity(opacity: uploading || failed ? .6 : 1, child: body),
            if (uploading)
              const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            if (failed)
              Icon(Icons.error_outline_rounded, color: p.danger, size: 30),
          ],
        ),
      ),
    );
  }

  Widget _placeholder(NexusPalette p) {
    return Container(
      width: 150,
      height: 150,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        color: p.isDark
            ? Colors.white.withValues(alpha: .06)
            : Colors.white.withValues(alpha: .5),
      ),
      child: Icon(Icons.emoji_emotions_outlined, color: p.ink3, size: 40),
    );
  }
}

/// A chat bubble: rounded corners and, on the last bubble of a run, a small
/// curved tail at the bottom corner (as in WhatsApp). The tail takes
/// [tailWidth] of the rect on its side; the body fills the rest.
class ChatBubbleShape extends ShapeBorder {
  static const tailWidth = 7.0;

  final BorderRadius radius;
  final bool tail;
  final bool tailRight;
  final BorderSide side;

  const ChatBubbleShape({
    required this.radius,
    this.tail = false,
    this.tailRight = true,
    this.side = BorderSide.none,
  });

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  Path _path(Rect rect) {
    if (!tail) return Path()..addRRect(radius.toRRect(rect));
    final body = tailRight
        ? Rect.fromLTRB(
            rect.left,
            rect.top,
            rect.right - tailWidth,
            rect.bottom,
          )
        : Rect.fromLTRB(
            rect.left + tailWidth,
            rect.top,
            rect.right,
            rect.bottom,
          );
    final b = body.bottom;
    final rise = math.min(12.0, body.height / 2);
    final Path tailPath;
    if (tailRight) {
      final x = body.right;
      tailPath = Path()
        ..moveTo(x - 1, b - rise)
        ..quadraticBezierTo(x + 1, b - 2, rect.right, b)
        ..lineTo(x - 6, b)
        ..close();
    } else {
      final x = body.left;
      tailPath = Path()
        ..moveTo(x + 1, b - rise)
        ..quadraticBezierTo(x - 1, b - 2, rect.left, b)
        ..lineTo(x + 6, b)
        ..close();
    }
    return Path.combine(
      PathOperation.union,
      Path()..addRRect(radius.toRRect(body)),
      tailPath,
    );
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    canvas.drawPath(_path(rect.deflate(side.width / 2)), side.toPaint());
  }

  @override
  ShapeBorder scale(double t) => ChatBubbleShape(
    radius: radius * t,
    tail: tail,
    tailRight: tailRight,
    side: side.scale(t),
  );

  @override
  bool operator ==(Object other) =>
      other is ChatBubbleShape &&
      other.radius == radius &&
      other.tail == tail &&
      other.tailRight == tailRight &&
      other.side == side;

  @override
  int get hashCode => Object.hash(radius, tail, tailRight, side);
}

/// Reports no intrinsic width, so an [IntrinsicWidth] parent sizes to the
/// other children (the photo) and this one wraps inside that width.
class _NoIntrinsicWidth extends SingleChildRenderObjectWidget {
  const _NoIntrinsicWidth({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderNoIntrinsicWidth();
}

class _RenderNoIntrinsicWidth extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;
}

/// The first link in [text] worth a card (http/https or www.), if any.
String? _firstPreviewUrl(String text) {
  final matches = _findUrlMatches(text);
  if (matches.isEmpty) return null;
  final uri = Uri.tryParse(matches.first.launchUrl);
  return uri != null && isFetchableUri(uri) ? uri.toString() : null;
}

/// A link's card in a message: the page's picture, title, description and
/// site. Shows nothing until loaded, and nothing when the page has none.
class _LinkPreviewCard extends StatefulWidget {
  const _LinkPreviewCard({super.key, required this.url, required this.isMe});
  final String url;
  final bool isMe;

  @override
  State<_LinkPreviewCard> createState() => _LinkPreviewCardState();
}

class _LinkPreviewCardState extends State<_LinkPreviewCard> {
  LinkPreview? _preview;
  bool _imageFailed = false;

  @override
  void initState() {
    super.initState();
    final service = LinkPreviewService.instance;
    if (service.isKnown(widget.url)) {
      _preview = service.known(widget.url);
    } else {
      service.preview(widget.url).then((value) {
        if (mounted && value != null) setState(() => _preview = value);
      });
    }
  }

  Future<void> _open() async {
    final uri = Uri.tryParse(widget.url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    if (preview == null) return const SizedBox.shrink();
    final p = NexusScope.of(context);
    final ink = widget.isMe ? Colors.white : p.ink;
    final soft = widget.isMe ? kMyBubbleInk2 : p.ink2;
    final width = math.min(250.0, MediaQuery.sizeOf(context).width * .74 - 34);
    final image = preview.imageUrl;
    final site = preview.siteName.isNotEmpty ? preview.siteName : preview.host;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: widget.isMe
            ? kMyBubbleInset
            : (p.isDark
                  ? Colors.white.withValues(alpha: .06)
                  : Colors.black.withValues(alpha: .045)),
        borderRadius: BorderRadius.circular(NexusRadius.sm),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('link-preview-card'),
          onTap: _open,
          child: SizedBox(
            width: width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (image != null && !_imageFailed)
                  SizedBox(
                    height: 130,
                    width: width,
                    child: Image.network(
                      image,
                      fit: BoxFit.cover,
                      cacheWidth:
                          (width * MediaQuery.devicePixelRatioOf(context))
                              .round(),
                      errorBuilder: (_, _, _) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) setState(() => _imageFailed = true);
                        });
                        return const SizedBox.shrink();
                      },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        preview.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          height: 1.3,
                        ),
                      ),
                      if (preview.description.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          preview.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: soft,
                            fontSize: 13,
                            height: 1.3,
                          ),
                        ),
                      ],
                      if (site.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          site,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: soft, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether [message] can join a photo album: a plain, sent photo (no
/// caption, reply, forward label, reactions; not a sticker or deleted).
bool isAlbumablePhoto(ChatMessage message) {
  final a = message.attachment;
  return a != null &&
      !message.isDeleted &&
      message.kind != ChatMessageKind.deleted &&
      !message.isFailed &&
      a.uploadState == ChatUploadState.uploaded &&
      _isImageAttachment(a) &&
      !_isStickerMessage(message) &&
      message.replyTo == null &&
      !message.isForwarded &&
      message.reactions.isEmpty &&
      messageCaption(message) == null;
}

/// The albums in [messages] (oldest first): runs of at least [minPhotos]
/// photos in a row from one sender, each within a minute of the one
/// before, on the same day. Each run is a list of indexes into [messages].
/// [breakBefore] (the first unread message) always starts a new run.
List<List<int>> photoAlbumRuns(
  List<ChatMessage> messages, {
  int minPhotos = 4,
  String? breakBefore,
}) {
  final runs = <List<int>>[];
  var current = <int>[];
  void close() {
    if (current.length >= minPhotos) runs.add(current);
    current = <int>[];
  }

  for (var i = 0; i < messages.length; i++) {
    final m = messages[i];
    if (!isAlbumablePhoto(m)) {
      close();
      continue;
    }
    if (current.isNotEmpty) {
      final prev = messages[current.last];
      final gap = m.createdAt.difference(prev.createdAt);
      final sameDay =
          m.createdAt.year == prev.createdAt.year &&
          m.createdAt.month == prev.createdAt.month &&
          m.createdAt.day == prev.createdAt.day;
      if (prev.senderId != m.senderId ||
          prev.isMe != m.isMe ||
          gap.isNegative ||
          gap > const Duration(minutes: 1) ||
          !sameDay ||
          m.localId == breakBefore) {
        close();
      }
    }
    current.add(i);
  }
  close();
  return runs;
}

/// The album: the first four photos in a 2×2 grid, the fourth showing
/// "+N" when there are more (as in WhatsApp). Tap a photo to open it.
class _PhotoAlbumGrid extends StatelessWidget {
  const _PhotoAlbumGrid({
    required this.photos,
    required this.bytes,
    this.waitsForTap = const [],
    required this.radius,
    required this.footer,
    required this.onOpen,
  });

  final List<ChatMessage> photos;
  final List<Uint8List?> bytes;
  final List<bool> waitsForTap;
  final BorderRadius radius;
  final Widget footer;
  final ValueChanged<ChatMessage>? onOpen;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final width = math.min(MediaQuery.sizeOf(context).width * .68 - 28, 280.0);
    const gap = 2.0;
    final side = (width - gap) / 2;
    final shown = photos.length > 4 ? 4 : photos.length;
    final more = photos.length - 4;
    final dpr = MediaQuery.devicePixelRatioOf(context);

    Widget tile(int i) {
      final data = i < bytes.length ? bytes[i] : null;
      final image = data != null && data.isNotEmpty
          ? Image.memory(
              data,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              cacheWidth: (side * dpr).round(),
              errorBuilder: (_, _, _) => ColoredBox(color: p.glassMid),
            )
          : ColoredBox(
              color: p.glassMid,
              child: i < waitsForTap.length && waitsForTap[i]
                  ? Center(
                      child: _DownloadBadge(
                        key: ValueKey('album-tap-to-download-$i'),
                      ),
                    )
                  : Icon(Icons.image_outlined, color: p.ink3),
            );
      return GestureDetector(
        key: ValueKey('album-photo-$i'),
        onTap: onOpen == null ? null : () => onOpen!(photos[i]),
        child: SizedBox(
          width: side,
          height: side,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Each one opens on its own; the album says how many there are.
              if (onOpen != null)
                Semantics(label: context.l10n.previewPhoto),
              image,
              if (i == 3 && more > 0)
                ColoredBox(
                  color: Colors.black.withValues(alpha: .45),
                  child: Center(
                    child: Text(
                      '+$more',
                      key: const ValueKey('album-more'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < shown; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: gap));
      rows.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            tile(i),
            if (i + 1 < shown) ...[const SizedBox(width: gap), tile(i + 1)],
          ],
        ),
      );
    }
    return Semantics(
      label: context.l10n.albumPhotos(photos.length),
      child: ClipRRect(
        key: const ValueKey('photo-album'),
        borderRadius: radius,
        child: SizedBox(
          width: width,
          child: Stack(
            children: [
              Column(mainAxisSize: MainAxisSize.min, children: rows),
              PositionedDirectional(end: 6, bottom: 6, child: footer),
            ],
          ),
        ),
      ),
    );
  }
}

/// A dark round badge with a download arrow, as on WhatsApp's media that
/// waits for a tap.
class _DownloadBadge extends StatelessWidget {
  const _DownloadBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .45),
        shape: BoxShape.circle,
      ),
      child: const Icon(Icons.download_rounded, color: Colors.white, size: 24),
    );
  }
}

/// A photo that isn't downloaded on this connection: the badge and how
/// big it is ("Tap to download · 1.2 MB").
class _TapToDownload extends StatelessWidget {
  const _TapToDownload({super.key, required this.sizeBytes});

  final int sizeBytes;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return ColoredBox(
      color: p.glassMid,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _DownloadBadge(),
            const SizedBox(height: 8),
            Text(
              sizeBytes > 0
                  ? context.l10n.tapToDownloadSize(
                      sizeForDisplay(context, readableBytes(sizeBytes)),
                    )
                  : context.l10n.tapToDownload,
              textAlign: TextAlign.center,
              style: TextStyle(color: p.ink2, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
