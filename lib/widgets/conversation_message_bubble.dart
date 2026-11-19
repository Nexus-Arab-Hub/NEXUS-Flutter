import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../models/text_match.dart';
import 'package:flutter/gestures.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/sticker_store.dart';
import 'nexus_ui/nexus_ui.dart';
import 'swipe_to_reply.dart';

class ConversationMessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isHighlighted;
  final String searchQuery;

  /// The in-chat search's current result: its matches get a stronger
  /// colour than the other results' so it stands out.
  final bool isActiveSearchMatch;

  /// Legacy double-tap hook. Reply no longer uses it (swipe-to-reply via
  /// [onReply] replaced it); kept optional for existing callers.
  final VoidCallback? onDoubleTap;

  /// Starts a reply to this message — triggered by swiping the bubble.
  /// Null disables swipe-to-reply.
  final VoidCallback? onReply;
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
  final ValueChanged<ChatMessage>? onPlayVoice;
  final ValueChanged<ChatReplyPreview>? onReplyPreviewTap;
  final bool isPlayingVoice;
  final bool isVoicePaused;
  final ValueNotifier<Duration>? voicePositionNotifier;
  final ValueChanged<Duration>? onSeekVoice;
  final Uint8List? photo;
  final bool readReceiptsEnabled;
  final bool hideAvatar;
  final bool isGroup;
  final bool showSenderHeader;
  final bool groupedWithPrevious;

  /// Actual image bytes for inline image rendering.
  ///
  /// This is supplied by the screen after resolving the persisted asset_id
  /// through the documented conversation download flow/cache.
  final Uint8List? inlineImageBytes;

  /// Chat theme gradient for MY bubbles (light → deep). Null = maroon.
  final List<Color>? themeColors;

  /// Voice playback speed shown on the playing voice note (1.0, 1.5, 2.0).
  final double voiceSpeed;

  /// Cycles the playback speed of the playing voice note.
  final VoidCallback? onVoiceSpeed;

  const ConversationMessageBubble({
    super.key,
    required this.message,
    required this.isHighlighted,
    required this.searchQuery,
    this.isActiveSearchMatch = false,
    this.onDoubleTap,
    this.onReply,
    required this.onRetry,
    this.onDeleteUnsent,
    this.onDeleteMessage,
    this.onDeleteForMe,
    this.onDownloadAttachment,
    this.onPlayVideo,
    this.onMakeSticker,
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
    this.groupedWithPrevious = false,
    this.inlineImageBytes,
    this.themeColors,
    this.voiceSpeed = 1.0,
    this.onVoiceSpeed,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final isMe = message.isMe;
    final screenWidth = MediaQuery.of(context).size.width;

    final maxBubbleWidth = screenWidth >= 900
        ? (isMe ? 560.0 : screenWidth * 0.78)
        : screenWidth * 0.74;

    return SwipeToReply(
      enabled: !(message.isDeleted || message.kind == ChatMessageKind.deleted),
      onReply: onReply,
      child: Padding(
      padding: EdgeInsets.only(top: groupedWithPrevious ? 1 : 5, bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment:
            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!isMe && isGroup) ...[
              if (!showSenderHeader)
                const SizedBox(width: 28)
              else
                Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: _MessageAvatar(
                path: message.senderAvatar,
                photo: photo,
                hidePhoto: hideAvatar,
                name: message.senderName,
                seed: message.senderId,
              ),
            ),
            const SizedBox(width: 8),
          ],
          IntrinsicWidth(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxBubbleWidth),
              child: Column(
                crossAxisAlignment:
                    isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isMe && isGroup && showSenderHeader) ...[
                    _SenderMetaLine(message: message),
                    const SizedBox(height: 4),
                  ],
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: message.isDeleted ? null : onDoubleTap,
                    onLongPress: () => _showMessageActions(context),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: _isSticker
                          ? EdgeInsets.zero
                          : EdgeInsets.symmetric(
                              horizontal: _isDeletedMessage ? 12 : 14,
                              vertical: _isDeletedMessage ? 7 : 10,
                            ),
                      decoration: _isSticker
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              border: isHighlighted
                                  ? Border.all(color: p.focusBorder, width: 2)
                                  : null,
                            )
                          : _bubbleDecoration(p),
                      child: _buildBubbleContent(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: _BubbleFooter(
                      message: message,
                      readReceiptsEnabled: readReceiptsEnabled,
                      isGroup: isGroup,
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
        ],
      ),
      ),
    );
  }

  bool get _isDeletedMessage =>
      message.isDeleted || message.kind == ChatMessageKind.deleted;

  /// A sticker: an image attachment whose name starts with `sticker_`.
  /// Drawn without the bubble, like WhatsApp.
  bool get _isSticker {
    final attachment = message.attachment;
    if (attachment == null || _isDeletedMessage) return false;
    return isStickerName(message.text) || isStickerName(attachment.fileName);
  }

  bool get _canMakeSticker {
    final attachment = message.attachment;
    return onMakeSticker != null &&
        attachment != null &&
        !_isSticker &&
        _isImageAttachment(attachment) &&
        inlineImageBytes != null &&
        inlineImageBytes!.isNotEmpty;
  }

  /// Glass bubble for others, maroon glass for mine (design `.b-them` /
  /// `.b-me`), a soft pill for deleted messages.
  BoxDecoration _bubbleDecoration(NexusPalette p) {
    final highlightBorder = isHighlighted
        ? Border.all(color: p.focusBorder, width: 2)
        : null;

    if (_isDeletedMessage) {
      return BoxDecoration(
        color: p.isDark
            ? Colors.white.withValues(alpha: .06)
            : Colors.white.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(999),
        border: highlightBorder,
      );
    }

    if (message.isMe) {
      final failed = message.isFailed;
      return BoxDecoration(
        borderRadius: _bubbleRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: themeColors != null
              ? [
                  themeColors![1].withValues(alpha: failed ? .6 : .94),
                  themeColors!.last.withValues(alpha: failed ? .6 : .94),
                ]
              : p.isDark
              ? [
                  const Color(0xFFCF4561).withValues(alpha: failed ? .55 : .88),
                  const Color(0xFFB8304A).withValues(alpha: failed ? .55 : .88),
                ]
              : [
                  const Color(0xFFA3283D).withValues(alpha: failed ? .6 : .92),
                  const Color(0xFF7A1426).withValues(alpha: failed ? .6 : .92),
                ],
        ),
        border: highlightBorder ??
            Border.all(color: Colors.white.withValues(alpha: .25)),
        boxShadow: [
          BoxShadow(
            color: (themeColors?.last ?? const Color(0xFF7A1426))
                .withValues(alpha: .22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      );
    }

    return BoxDecoration(
      borderRadius: _bubbleRadius,
      color: p.isDark
          ? Colors.white.withValues(alpha: .08)
          : Colors.white.withValues(alpha: .72),
      border: highlightBorder ??
          Border.all(
            color: p.isDark
                ? Colors.white.withValues(alpha: .12)
                : Colors.white.withValues(alpha: .85),
          ),
      boxShadow: [
        BoxShadow(
          color: p.isDark
              ? Colors.black.withValues(alpha: .25)
              : const Color(0xFF7A1426).withValues(alpha: .06),
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }

  /// "Delete for me" needs the server identity (conversation_id, seq_id) to
  /// key the local record, so unsent messages (no seq_id) use the existing
  /// unsent-delete path instead.
  bool get _canDeleteForMe =>
      !(message.isDeleted || message.kind == ChatMessageKind.deleted) &&
      message.seqId != null &&
      onDeleteForMe != null;

  /// The backend authorizes DELETE_MESSAGE by identity/role only (sender,
  /// or admin/owner) with no time limit — deletion availability here is
  /// governed solely by having a server seq_id; an unauthorized attempt is
  /// answered by the backend's ERROR frame.
  /// For local unsent/failed messages, client-side deletion is available
  /// for the sender via onDeleteUnsent.
  bool get _canDeleteMessage {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return false;
    }

    if (message.canDeleteUnsentMessage && onDeleteUnsent != null) {
      return true;
    }

    if (message.seqId == null) {
      return false;
    }

    if (onDeleteMessage == null) {
      return false;
    }

    return true;
  }

  String? get _deleteDisabledReason {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return 'This message was already deleted.';
    }

    if (message.canDeleteUnsentMessage) {
      return onDeleteUnsent == null ? 'Delete unavailable' : null;
    }

    if (message.seqId == null) {
      return 'Message is not sent yet';
    }

    if (onDeleteMessage == null) {
      return 'Delete unavailable';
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
    final canDelete = _canDeleteMessage || _canDeleteForMe;
    final disabledReason = canDelete ? null : _deleteDisabledReason;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
            decoration: BoxDecoration(
              color: NexusScope.of(context).isDark
                  ? const Color(0xF21C1018)
                  : Colors.white.withValues(alpha: .96),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(
                color: NexusScope.of(context).isDark
                    ? Colors.white.withValues(alpha: .1)
                    : Colors.white,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            // ListTile paints on the nearest Material; without one below the
            // decorated Container, Flutter flags the tiles as invisible-splash.
            child: Material(
              type: MaterialType.transparency,
              child: ListTileTheme(
                textColor: NexusScope.of(context).ink,
                iconColor: NexusScope.of(context).ink2,
                child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4D6DA),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                if (_canMakeSticker)
                  ListTile(
                    leading: const Icon(
                      Icons.auto_awesome_outlined,
                      color: kChatAccentColor,
                    ),
                    title: const Text(
                      'Make sticker',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      onMakeSticker!.call(message);
                    },
                  ),
                if (message.isMe &&
                    message.seqId == null &&
                    message.isEligibleForRetry() &&
                    (message.status == ChatMessageStatus.pending ||
                        message.status == ChatMessageStatus.failed))
                  ListTile(
                    leading: const Icon(
                      Icons.refresh_rounded,
                      color: kChatAccentColor,
                    ),
                    title: const Text(
                      'Retry Send',
                      style: TextStyle(
                        color: Color(0xFF1A1C1E),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      onRetry.call();
                    },
                  ),
                ListTile(
                  enabled: canDelete,
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: canDelete
                        ? kChatAccentColor
                        : const Color(0xFF9AA0A6),
                  ),
                  title: Text(
                    'Delete Message',
                    style: TextStyle(
                      color: canDelete
                          ? const Color(0xFF1A1C1E)
                          : const Color(0xFF9AA0A6),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: disabledReason == null
                      ? null
                      : Text(
                          disabledReason,
                          style: const TextStyle(
                            color: Color(0xFF7A8086),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                  onTap: canDelete
                      ? () {
                          Navigator.pop(sheetContext);
                          if (message.canDeleteUnsentMessage && onDeleteUnsent != null) {
                            // Unsent drafts only exist locally: unchanged.
                            onDeleteUnsent!.call();
                          } else if (context.mounted) {
                            _showDeleteChoice(context);
                          }
                        }
                      : null,
                ),
              ],
            ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Second step of deleting: the user picks the scope. Nothing is deleted
  /// until one of the two options is tapped.
  void _showDeleteChoice(BuildContext context) {
    final everyoneAvailable = _canDeleteMessage;
    final everyoneReason = _deleteDisabledReason;
    final forMeAvailable = _canDeleteForMe;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
            decoration: BoxDecoration(
              color: NexusScope.of(context).isDark
                  ? const Color(0xF21C1018)
                  : Colors.white.withValues(alpha: .96),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(
                color: NexusScope.of(context).isDark
                    ? Colors.white.withValues(alpha: .1)
                    : Colors.white,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: ListTileTheme(
                textColor: NexusScope.of(context).ink,
                iconColor: NexusScope.of(context).ink2,
                child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 6, 20, 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'Delete message?',
                      style: TextStyle(
                        color: Color(0xFF1A1C1E),
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                ListTile(
                  key: const ValueKey('delete-for-everyone'),
                  enabled: everyoneAvailable,
                  leading: Icon(
                    Icons.delete_forever_outlined,
                    color: everyoneAvailable
                        ? kChatAccentColor
                        : const Color(0xFF9AA0A6),
                  ),
                  title: const Text(
                    'Delete for everyone',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    everyoneAvailable
                        ? 'Removes this message for all participants, '
                            'subject to your permissions in this chat.'
                        : (everyoneReason ?? 'Delete unavailable'),
                    style: const TextStyle(fontSize: 12),
                  ),
                  onTap: everyoneAvailable
                      ? () {
                          Navigator.pop(sheetContext);
                          onDeleteMessage?.call(message);
                        }
                      : null,
                ),
                ListTile(
                  key: const ValueKey('delete-for-me'),
                  enabled: forMeAvailable,
                  leading: Icon(
                    Icons.visibility_off_outlined,
                    color: forMeAvailable
                        ? kChatAccentColor
                        : const Color(0xFF9AA0A6),
                  ),
                  title: const Text(
                    'Delete for me',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Removes it from your chat history on this device only. '
                    'Other participants still see it.',
                    style: TextStyle(fontSize: 12),
                  ),
                  onTap: forMeAvailable
                      ? () {
                          Navigator.pop(sheetContext);
                          onDeleteForMe?.call(message);
                        }
                      : null,
                ),
                TextButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('Cancel'),
                ),
              ],
            ),
              ),
            ),
          ),
        );
      },
    );
  }

  BorderRadius get _bubbleRadius {
    final isMe = message.isMe;

    return BorderRadius.only(
      topLeft: const Radius.circular(20),
      topRight: const Radius.circular(20),
      bottomLeft: Radius.circular(isMe ? 20 : 6),
      bottomRight: Radius.circular(isMe ? 6 : 20),
    );
  }

  Widget _buildBubbleContent(BuildContext context) {
    final children = <Widget>[];

    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      children.add(const _DeletedMessageContent());

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      );
    }

    if (message.replyTo != null) {
      children.add(
        _BubbleReplyPreview(
          reply: message.replyTo!,
          isMe: message.isMe,
          onTap: onReplyPreviewTap == null
              ? null
              : () => onReplyPreviewTap!.call(message.replyTo!),
        ),
      );
      children.add(const SizedBox(height: 8));
    }

    final attachment = message.attachment;

    if (_isSticker && attachment != null) {
      children.add(
        _StickerContent(
          attachment: attachment,
          bytes: inlineImageBytes,
          onTap: onDownloadAttachment,
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      );
    }

    if (message.kind == ChatMessageKind.voice ||
        (attachment != null && _isVoiceOrAudioAttachment(attachment))) {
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
        ),
      );
    } else if (attachment != null &&
        _isVideoAttachment(attachment, message.text)) {
      children.add(
        _VideoAttachmentCard(
          attachment: attachment,
          isMe: message.isMe,
          onTap: onPlayVideo ?? onDownloadAttachment,
        ),
      );
    } else if (attachment != null && _isImageAttachment(attachment)) {
      children.add(
        _ImageAttachmentContent(
          attachment: attachment,
          imageBytes: inlineImageBytes,
          isMe: message.isMe,
          onTap: onDownloadAttachment,
        ),
      );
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
        children.add(
          _HighlightedMessageText(
            text: text,
            searchQuery: searchQuery,
            isActiveMatch: isActiveSearchMatch,
            style: TextStyle(
              color: message.isMe ? Colors.white : NexusScope.of(context).ink,
              fontSize: 14,
              height: 1.45,
              fontWeight: FontWeight.w500,
            ),
          ),
        );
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}

class _MessageAvatar extends StatelessWidget {
  final String path;
  final Uint8List? photo;
  final bool hidePhoto;
  final String name;
  final String seed;

  const _MessageAvatar({
    required this.path,
    this.photo,
    this.hidePhoto = false,
    this.name = '',
    this.seed = '',
  });

  static const double _size = 28;

  @override
  Widget build(BuildContext context) {
    if (hidePhoto) {
      return _fallback();
    }

    if (photo != null && photo!.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          photo!,
          width: _size,
          height: _size,
          // 2x: "cover" crops a landscape photo, so it needs more width.
          cacheWidth:
              (_size * 2 * MediaQuery.devicePixelRatioOf(context)).round(),
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _fallback(),
        ),
      );
    }

    if (path.startsWith('http://') || path.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          path,
          width: _size,
          height: _size,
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
      size: _size,
    );
  }
}

class _SenderMetaLine extends StatelessWidget {
  final ChatMessage message;

  const _SenderMetaLine({
    required this.message,
  });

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
                  color: Color(0xFF6C7378),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            const TextSpan(
              text: 'You',
              style: TextStyle(
                color: Color(0xFF111315),
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        textAlign: TextAlign.right,
      );
    }

    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: message.senderName,
            style: TextStyle(
              color: NexusScope.of(context).isDark
                  ? const Color(0xFFF7B6C4)
                  : const Color(0xFF7A1426),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (message.senderUsername.isNotEmpty)
            TextSpan(
              text: ' ${message.senderUsername}'.trimRight(),
              style: TextStyle(
                color: NexusScope.of(context).ink3,
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
      textAlign: TextAlign.left,
    );
    // (sender line is shown for other people only)
  }
}

class _BubbleFooter extends StatelessWidget {
  final ChatMessage message;
  final bool readReceiptsEnabled;
  final bool isGroup;

  const _BubbleFooter({
    required this.message,
    this.readReceiptsEnabled = true,
    this.isGroup = false,
  });

  @override
  Widget build(BuildContext context) {
    final timeLabel = _formatTimestamp(
      message.createdAt,
      message.seqId == null,
    );

    final metaText = timeLabel;

    return Align(
      alignment:
          message.isMe ? Alignment.bottomRight : Alignment.bottomLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            metaText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _footerTextColor(NexusScope.of(context)),
              fontSize: 10.2,
              fontWeight: FontWeight.w600,
              height: 1,
            ),
          ),
          if (message.isMe) ...[
            const SizedBox(width: 5),
            _MessageStatusIndicator(
              status: message.status,
              readReceiptsEnabled: readReceiptsEnabled,
              isGroup: isGroup,
            ),
          ],
        ],
      ),
    );
  }

  Color _footerTextColor(NexusPalette p) {
    if (message.status == ChatMessageStatus.failed) {
      return const Color(0xFF8F2030);
    }

    if (message.isMe) {
      return p.isDark ? const Color(0xFFF7B6C4) : const Color(0xFF7A1426);
    }

    return p.ink3;
  }
}

class _MessageStatusIndicator extends StatelessWidget {
  final ChatMessageStatus status;
  final bool readReceiptsEnabled;
  final bool isGroup;

  const _MessageStatusIndicator({
    required this.status,
    this.readReceiptsEnabled = true,
    this.isGroup = false,
  });

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case ChatMessageStatus.pending:
        return const Icon(
          Icons.schedule_rounded,
          color: Color(0xFF6C7378),
          size: 13,
        );

      case ChatMessageStatus.sent:
        return const Icon(
          Icons.done_rounded,
          color: Color(0xFF6C7378),
          size: 14,
        );

      case ChatMessageStatus.delivered:
        return const Icon(
          Icons.done_all_rounded,
          color: Color(0xFF6C7378),
          size: 14,
        );

      case ChatMessageStatus.read:
        Color tickColor;
        if (isGroup) {
          // NEXUS maroon: group read receipts are always shown.
          tickColor = const Color(0xFF8F2030);
        } else if (readReceiptsEnabled) {
          // NEXUS maroon: read, and the user shares read receipts.
          tickColor = const Color(0xFF8F2030);
        } else {
          tickColor = const Color(0xFF6C7378); // Grey double checkmarks when read receipts disabled
        }
        return Icon(
          Icons.done_all_rounded,
          color: tickColor,
          size: 14,
        );

      case ChatMessageStatus.failed:
        return const Icon(
          Icons.error_outline_rounded,
          color: kChatAccentColor,
          size: 14,
        );
    }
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
    // 'Upload failed' is definitive — the REST upload itself failed, the
    // server never saw the message. Everything else is a SEND_ACK{FAILED}
    // (or transport failure): per the backend contract that means the send
    // is UNCONFIRMED, not that delivery failed — the server may still have
    // persisted it, and the repair sync may recover the message to SENT.
    final failureText = message.attachment?.uploadState == ChatUploadState.failed
        ? 'Upload failed'
        : 'Not sent';
    final canRetry = message.isEligibleForRetry();
    final canDelete = message.canDeleteUnsentMessage && onDelete != null;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          failureText,
          style: const TextStyle(
            color: kChatAccentColor,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (canRetry) ...[
          const SizedBox(width: 7),
          InkWell(
            onTap: onRetry,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFF7DDE2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Retry',
                style: TextStyle(
                  color: kChatAccentColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
        if (canDelete) ...[
          const SizedBox(width: 7),
          InkWell(
            onTap: onDelete,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFF7DDE2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Delete',
                style: TextStyle(
                  color: kChatAccentColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ],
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
        Text(
          'This message was deleted',
          style: TextStyle(
            color: p.ink3,
            fontSize: 12.5,
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w600,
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
    final canNavigate = onTap != null && reply.seqId != null;

    final content = Container(
      constraints: const BoxConstraints(minWidth: 160),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
      decoration: BoxDecoration(
        color: isMe
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFFF6DCDF).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border(
          left: BorderSide(
            color: isMe ? const Color(0xFFFF7A59) : kChatAccentColor,
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            reply.senderName.trim().isEmpty
                ? 'Replied message'
                : reply.senderName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isMe ? Colors.white : kChatAccentColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            reply.previewText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isMe ? const Color(0xFFF6DCDF) : const Color(0xFF4E5960),
              fontSize: 11.3,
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
      label: 'Jump to replied message',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: content,
      ),
    );
  }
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
  });

  @override
  State<_HighlightedMessageText> createState() =>
      _HighlightedMessageTextState();
}

class _HighlightedMessageTextState extends State<_HighlightedMessageText> {
  final List<TapGestureRecognizer> _recognizers = [];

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

  List<InlineSpan> _spans() {
    if (_cachedSpans != null &&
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
      text: widget.text,
      searchQuery: widget.searchQuery,
      isActiveMatch: widget.isActiveMatch,
      baseStyle: widget.style,
      onTapUrl: _launchUrl,
      recognizers: _recognizers,
    );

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
        const SnackBar(
          content: Text('Could not open the link.'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: kChatAccentColor,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(style: widget.style, children: _spans()),
    );
  }
}

class _ImageAttachmentContent extends StatelessWidget {
  final ChatAttachment attachment;
  final Uint8List? imageBytes;
  final bool isMe;
  final VoidCallback? onTap;

  const _ImageAttachmentContent({
    required this.attachment,
    required this.imageBytes,
    required this.isMe,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isUploading = attachment.uploadState == ChatUploadState.uploading;
    final isFailed = attachment.uploadState == ChatUploadState.failed;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(
            minWidth: 170,
            maxWidth: 240,
            minHeight: 120,
            maxHeight: 300,
          ),
          color: Colors.white.withValues(alpha: isMe ? .92 : .85),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (imageBytes != null && imageBytes!.isNotEmpty)
                Flexible(
                  child: Image.memory(
                    imageBytes!,
                    // Decoded at the box's largest width, not the photo's
                    // full resolution (a camera photo is ~12 MP).
                    cacheWidth: (240 *
                            MediaQuery.devicePixelRatioOf(context))
                        .round(),
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      return _ImagePlaceholder(
                        isUploading: isUploading,
                        isFailed: isFailed,
                        fileName: attachment.fileName,
                      );
                    },
                  ),
                )
              else
                _ImagePlaceholder(
                  isUploading: isUploading,
                  isFailed: isFailed,
                  fileName: attachment.fileName,
                ),
              if (isUploading || isFailed)
                _AttachmentProgressLine(
                  isUploading: isUploading,
                  isFailed: isFailed,
                  progress: attachment.uploadProgress,
                  failedLabel: 'Image upload failed',
                  uploadingLabel: 'Uploading image...',
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImagePlaceholder extends StatelessWidget {
  final bool isUploading;
  final bool isFailed;
  final String fileName;

  const _ImagePlaceholder({
    required this.isUploading,
    required this.isFailed,
    required this.fileName,
  });

  @override
  Widget build(BuildContext context) {
    final label = isFailed
        ? 'Image unavailable'
        : isUploading
            ? 'Preparing image...'
            : 'Tap to load image';

    return SizedBox(
      width: 220,
      height: 145,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isFailed ? Icons.broken_image_outlined : Icons.image_outlined,
            color: isFailed ? kChatAccentColor : const Color(0xFF5E6970),
            size: 34,
          ),
          const SizedBox(height: 8),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isFailed ? kChatAccentColor : const Color(0xFF4E5960),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (fileName.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF68737A),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ],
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

    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 220,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: isMe ? .92 : .85),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isPdf
                        ? const Color(0xFFFFE7EA)
                        : const Color(0xFFEAF3F7),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    isPdf
                        ? Icons.picture_as_pdf_rounded
                        : Icons.insert_drive_file_outlined,
                    color: isPdf ? kChatAccentColor : const Color(0xFF4A555B),
                    size: 23,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _displayAttachmentName(attachment),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF344047),
                          fontSize: 12.5,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _documentMetaLabel(attachment),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF68737A),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.open_in_new_rounded,
                  color: Color(0xFF4C555B),
                  size: 17,
                ),
              ],
            ),
            if (isUploading || isFailed)
              _AttachmentProgressLine(
                isUploading: isUploading,
                isFailed: isFailed,
                progress: attachment.uploadProgress,
                failedLabel: 'Document upload failed',
                uploadingLabel: 'Uploading document...',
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

  const _AssetInlineChip({
    required this.attachment,
    this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final assetLabel = attachment.assetId.isNotEmpty
        ? '[Asset: #${attachment.assetId}]'
        : _displayAttachmentName(attachment);

    return InkWell(
      onTap: onDownload,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .85),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.attachment_rounded,
              size: 14,
              color: Color(0xFF4C555B),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                assetLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF4C555B),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.download_rounded,
              size: 14,
              color: Color(0xFF4C555B),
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
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 188,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: isMe ? .92 : .85),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.insert_drive_file_outlined,
                  color: Color(0xFF4A555B),
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _displayAttachmentName(attachment),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF344047),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (attachment.readableSize.isNotEmpty) ...[
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.only(left: 30),
                child: Text(
                  attachment.readableSize,
                  style: const TextStyle(
                    color: Color(0xFF68737A),
                    fontSize: 10.5,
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
                failedLabel: 'Upload failed',
                uploadingLabel: 'Uploading...',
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
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: isFailed
                  ? 0
                  : safeProgress > 0
                      ? safeProgress
                      : null,
              minHeight: 4,
              backgroundColor: const Color(0xFFB9C4CA),
              valueColor: AlwaysStoppedAnimation<Color>(
                isFailed ? kChatAccentColor : const Color(0xFF61747C),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            isFailed ? failedLabel : uploadingLabel,
            style: TextStyle(
              color: isFailed ? kChatAccentColor : const Color(0xFF68737A),
              fontSize: 10.5,
              fontWeight: isFailed ? FontWeight.w800 : FontWeight.w600,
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

  const _VoiceMessageContent({
    required this.message,
    required this.isPlaying,
    this.isPaused = false,
    required this.onTap,
    this.positionNotifier,
    this.onSeek,
    this.speed = 1.0,
    this.onSpeed,
  });

  @override
  State<_VoiceMessageContent> createState() => _VoiceMessageContentState();
}

class _VoiceMessageContentState extends State<_VoiceMessageContent> {
  static const List<double> _barHeights = [
    7, 12, 18, 10, 22, 14, 8, 19, 13, 16, 22, 11,
    15, 20, 9, 17, 21, 12, 18, 10, 14, 19, 11, 8,
  ];

  double? _dragMilliseconds;

  @override
  void didUpdateWidget(covariant _VoiceMessageContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!widget.isPlaying && !widget.isPaused) && _dragMilliseconds != null) {
      _dragMilliseconds = null;
    }
  }

  /// While a voice note plays, the played part of the wave turns colourful.
  static const List<Color> _waveColors = [
    Color(0xFFE0466A),
    Color(0xFFFF7A59),
    Color(0xFFF2A93B),
    Color(0xFF5B8DEF),
  ];

  Color _playingBarColor(int i, bool onMaroon) {
    if (onMaroon) {
      return i.isEven ? Colors.white : const Color(0xFFFFD6A5);
    }
    return _waveColors[(i ~/ 3) % _waveColors.length];
  }

  String get _speedLabel {
    final s = widget.speed;
    return s == s.roundToDouble() ? '${s.toInt()}x' : '${s}x';
  }

  Widget _speedChip(bool onMaroon) {
    return GestureDetector(
      onTap: widget.onSpeed,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.only(left: 8),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: onMaroon
              ? Colors.white.withValues(alpha: .22)
              : const Color(0xFFF6DCDF),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          _speedLabel,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: onMaroon ? Colors.white : const Color(0xFF7A1426),
          ),
        ),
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
  }) {
    const waveformWidth = 120.0;
    const waveformHeight = 26.0;
    const thumbRadius = 4.25; // 8.5px diameter
    final clampedFraction = progressFraction.clamp(0.0, 1.0);
    final onMaroon = widget.message.isMe;
    final activeColor = canPlay
        ? (onMaroon ? Colors.white : kChatAccentColor)
        : const Color(0xFF9AA0A6);
    final inactiveColor = onMaroon
        ? Colors.white.withValues(alpha: .35)
        : const Color(0xFFE7C3CA);
    final thumbColor = canPlay
        ? (onMaroon ? Colors.white : kChatAccentColor)
        : const Color(0xFF9AA0A6);

    final thumbX = (clampedFraction * (waveformWidth - thumbRadius * 2)) + thumbRadius;

    final waveformWidget = SizedBox(
      width: waveformWidth,
      height: waveformHeight,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var i = 0; i < _barHeights.length; i++) ...[
                Builder(
                  builder: (context) {
                    final barFraction = (i + 0.5) / _barHeights.length;
                    final isBarActive = isActive && barFraction <= clampedFraction;
                    return Container(
                      width: 2.5,
                      height: _barHeights[i],
                      decoration: BoxDecoration(
                        color: isBarActive
                            ? (widget.isPlaying && canPlay
                                ? _playingBarColor(i, widget.message.isMe)
                                : activeColor)
                            : inactiveColor,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    );
                  },
                ),
              ],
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
          else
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
        final fraction = (details.localPosition.dx / waveformWidth).clamp(0.0, 1.0);
        final targetMs = (fraction * totalMs).round();
        widget.onSeek?.call(Duration(milliseconds: targetMs));
      },
      onHorizontalDragStart: (details) {
        final fraction = (details.localPosition.dx / waveformWidth).clamp(0.0, 1.0);
        setState(() {
          _dragMilliseconds = fraction * totalMs;
        });
      },
      onHorizontalDragUpdate: (details) {
        final fraction = (details.localPosition.dx / waveformWidth).clamp(0.0, 1.0);
        setState(() {
          _dragMilliseconds = fraction * totalMs;
        });
      },
      onHorizontalDragEnd: (details) {
        if (_dragMilliseconds != null) {
          widget.onSeek?.call(Duration(milliseconds: _dragMilliseconds!.round()));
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
    final totalDurationLabel = attachment?.readableDuration ?? '0:00';
    final totalMs = totalDuration?.inMilliseconds.toDouble() ?? 0.0;

    final uploadState = attachment?.uploadState ?? ChatUploadState.none;
    final isUploading = uploadState == ChatUploadState.uploading;
    final isFailed = uploadState == ChatUploadState.failed;
    final canPlay = !isUploading && !isFailed && widget.onTap != null;

    final isActive = canPlay && (widget.isPlaying || widget.isPaused);
    final canSeek = isActive && totalMs > 0.0 && widget.onSeek != null;

    final progress =
        (attachment?.uploadProgress ?? 0).clamp(0.0, 1.0).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: canPlay ? widget.onTap : null,
              borderRadius: BorderRadius.circular(18),
              child: Icon(
                widget.isPlaying
                    ? Icons.pause_circle_filled
                    : Icons.play_circle_fill,
                color: canPlay
                    ? (widget.message.isMe ? Colors.white : kChatAccentColor)
                    : const Color(0xFF9AA0A6),
                size: 36,
              ),
            ),
            const SizedBox(width: 4),
            if (isActive && widget.positionNotifier != null)
              ValueListenableBuilder<Duration>(
                valueListenable: widget.positionNotifier!,
                builder: (context, position, _) {
                  final rawPosMs = _dragMilliseconds ??
                      position.inMilliseconds.toDouble();
                  final progressFraction = totalMs > 0.0
                      ? (rawPosMs / totalMs).clamp(0.0, 1.0)
                      : 0.0;

                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildWaveform(
                        context: context,
                        progressFraction: progressFraction,
                        isActive: true,
                        canPlay: canPlay,
                        canSeek: canSeek,
                        totalMs: totalMs,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        totalDurationLabel,
                        style: TextStyle(
                          color: widget.message.isMe
                              ? Colors.white
                              : NexusScope.of(context).ink,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (widget.onSpeed != null)
                        _speedChip(widget.message.isMe),
                    ],
                  );
                },
              )
            else
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildWaveform(
                    context: context,
                    progressFraction: 0.0,
                    isActive: false,
                    canPlay: canPlay,
                    canSeek: false,
                    totalMs: totalMs,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    totalDurationLabel,
                    style: TextStyle(
                      color: canPlay
                          ? (widget.message.isMe
                              ? Colors.white
                              : NexusScope.of(context).ink)
                          : const Color(0xFF9AA0A6),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
          ],
        ),
        if (isUploading || isFailed) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: 190,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: isFailed
                    ? 0
                    : progress > 0
                        ? progress
                        : null,
                minHeight: 4,
                backgroundColor: const Color(0xFFB9C4CA),
                valueColor: AlwaysStoppedAnimation<Color>(
                  isFailed ? kChatAccentColor : const Color(0xFF61747C),
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            isFailed ? 'Voice upload failed' : 'Preparing voice upload...',
            style: TextStyle(
              color: isFailed ? kChatAccentColor : const Color(0xFF68737A),
              fontSize: 10.5,
              fontWeight: isFailed ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}

String _formatTimestamp(DateTime timestamp, bool isLocalOnly) {
  final now = DateTime.now();
  final difference = now.difference(timestamp);

  if (isLocalOnly && !difference.isNegative && difference.inMinutes < 10) {
    return 'Just now';
  }

  final hour = timestamp.hour;
  final minute = timestamp.minute.toString().padLeft(2, '0');
  final period = hour >= 12 ? 'PM' : 'AM';
  final hour12 = hour % 12 == 0 ? 12 : hour % 12;

  return '$hour12:$minute $period';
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

    final launch =
        raw.toLowerCase().startsWith('www.') ? 'https://$raw' : raw;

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
  bool isActiveMatch = false,
}) {
  // Matches are found once over the whole message (the same rule as the
  // search count), then applied to every segment, links included — so what
  // is highlighted is exactly what was counted, even across a link.
  final matches = findSearchMatches(text, searchQuery);
  final highlight = _searchHighlightStyle(isActiveMatch);
  final urlMatches = _findUrlMatches(text);

  if (urlMatches.isEmpty) {
    return _highlightedRange(text, 0, text.length, matches, baseStyle, highlight);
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
        ),
      );
    }

    final recognizer = TapGestureRecognizer()
      ..onTap = () => onTapUrl(match.launchUrl);
    recognizers.add(recognizer);

    final linkStyle = baseStyle.copyWith(
      color: baseStyle.color == Colors.white ? Colors.white : kChatAccentColor,
      decoration: TextDecoration.underline,
      decorationColor:
          baseStyle.color == Colors.white ? Colors.white : kChatAccentColor,
      fontWeight: FontWeight.w600,
    );

    spans.addAll(
      _highlightedRange(
        text,
        match.start,
        match.end,
        matches,
        linkStyle,
        highlight,
        recognizer: recognizer,
      ),
    );

    cursor = match.end;
  }

  if (cursor < text.length) {
    spans.addAll(
      _highlightedRange(
        text,
        cursor,
        text.length,
        matches,
        baseStyle,
        highlight,
      ),
    );
  }

  return spans;
}

/// Search-match colours: light yellow for every result, a stronger amber for
/// the current one (the result the ↑/↓ arrows are on).
TextStyle _searchHighlightStyle(bool isActiveMatch) => TextStyle(
      backgroundColor:
          isActiveMatch ? const Color(0xFFFFB020) : const Color(0xFFFFE08A),
      color: const Color(0xFF111315),
      fontWeight: FontWeight.w800,
    );

/// Spans for text[from, to): parts inside [matches] get [highlight] merged
/// over [style]. Offsets are the full message's, so a match that crosses a
/// segment boundary is still highlighted on both sides.
List<InlineSpan> _highlightedRange(
  String text,
  int from,
  int to,
  List<({int start, int end})> matches,
  TextStyle style,
  TextStyle highlight, {
  TapGestureRecognizer? recognizer,
}) {
  final spans = <InlineSpan>[];
  var cursor = from;

  for (final match in matches) {
    if (match.end <= from) continue;
    if (match.start >= to) break;

    final start = match.start < from ? from : match.start;
    final end = match.end > to ? to : match.end;

    if (start > cursor) {
      spans.add(TextSpan(
        text: text.substring(cursor, start),
        style: recognizer == null ? null : style,
        recognizer: recognizer,
      ));
    }
    spans.add(TextSpan(
      text: text.substring(start, end),
      style: style.merge(highlight),
      recognizer: recognizer,
    ));
    cursor = end;
  }

  if (cursor < to) {
    spans.add(TextSpan(
      text: text.substring(cursor, to),
      style: recognizer == null ? null : style,
      recognizer: recognizer,
    ));
  }

  return spans;
}

bool _isImageAttachment(ChatAttachment attachment) {
  final mime = attachment.mimeType.toLowerCase().trim();
  final ext = _extensionOf(attachment.fileName);

  if (mime.startsWith('image/')) return true;

  return const {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
  }.contains(ext);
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

  return 'Attachment';
}

String _documentMetaLabel(ChatAttachment attachment) {
  final parts = <String>[];

  if (_isPdfAttachment(attachment)) {
    parts.add('PDF');
  } else {
    parts.add('Document');
  }

  if (attachment.readableSize.isNotEmpty) {
    parts.add(attachment.readableSize);
  }

  return parts.join(' • ');
}

const Set<String> _kVideoExtensions = {
  'mp4', 'm4v', 'mov', 'webm', 'avi', 'mkv', '3gp',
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
  final bool isMe;
  final VoidCallback? onTap;

  const _VideoAttachmentCard({
    required this.attachment,
    required this.isMe,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isUploading = attachment.uploadState == ChatUploadState.uploading;
    final isFailed = attachment.uploadState == ChatUploadState.failed;
    final duration = attachment.duration;
    final size = attachment.readableSize;
    final meta = [
      if (duration != null && duration > Duration.zero)
        '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}',
      if (size.isNotEmpty) size,
    ].join(' · ');

    return InkWell(
      onTap: isUploading ? null : onTap,
      borderRadius: BorderRadius.circular(14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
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
                      Positioned(
                        right: -18,
                        top: -18,
                        child: Container(
                          width: 90,
                          height: 90,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFFE0466A)
                                .withValues(alpha: .18),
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
                          child: isUploading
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
                      Positioned(
                        left: 10,
                        bottom: 8,
                        right: 10,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.videocam_rounded,
                              size: 15,
                              color: Colors.white70,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                meta.isEmpty ? 'Video' : 'Video · $meta',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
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
                  failedLabel: 'Video upload failed',
                  uploadingLabel: 'Uploading video...',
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
  final VoidCallback? onTap;

  const _StickerContent({
    required this.attachment,
    required this.bytes,
    this.onTap,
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
      onTap: bytes == null ? onTap : null,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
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
        borderRadius: BorderRadius.circular(22),
        color: p.isDark
            ? Colors.white.withValues(alpha: .06)
            : Colors.white.withValues(alpha: .5),
      ),
      child: Icon(Icons.emoji_emotions_outlined, color: p.ink3, size: 40),
    );
  }
}
