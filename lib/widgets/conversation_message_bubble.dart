import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';

class ConversationMessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isHighlighted;
  final String searchQuery;
  final VoidCallback onDoubleTap;
  final VoidCallback onRetry;
  final ValueChanged<ChatMessage>? onDeleteMessage;
  final VoidCallback? onDownloadAttachment;
  final ValueChanged<ChatMessage>? onPlayVoice;
  final bool isPlayingVoice;
  final Uint8List? photo;
  final bool readReceiptsEnabled;
  final bool hideAvatar;

  const ConversationMessageBubble({
    super.key,
    required this.message,
    required this.isHighlighted,
    required this.searchQuery,
    required this.onDoubleTap,
    required this.onRetry,
    this.onDeleteMessage,
    this.onDownloadAttachment,
    this.onPlayVoice,
    this.isPlayingVoice = false,
    this.photo,
    this.readReceiptsEnabled = true,
    this.hideAvatar = false,
  });

  @override
  Widget build(BuildContext context) {
    final isMe = message.isMe;
    final screenWidth = MediaQuery.of(context).size.width;

    final maxBubbleWidth = screenWidth >= 900
        ? (isMe ? 560.0 : screenWidth * 0.78)
        : screenWidth * 0.70;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment:
            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!isMe) ...[
            _MessageAvatar(
              path: message.senderAvatar,
              photo: photo,
              hidePhoto: hideAvatar,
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
                  _SenderMetaLine(message: message),
                  const SizedBox(height: 4),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: message.isDeleted ? null : onDoubleTap,
                    onLongPress: () => _showMessageActions(context),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: EdgeInsets.symmetric(
                        horizontal: message.isDeleted ? 8 : 12,
                        vertical: message.isDeleted ? 6 : 8,
                      ),
                      decoration: BoxDecoration(
                        color: _bubbleColor,
                        borderRadius: _bubbleRadius,
                        border: Border.all(
                          color: isHighlighted
                              ? kChatAccentColor
                              : Colors.transparent,
                          width: isHighlighted ? 1.6 : 0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.035),
                            blurRadius: 7,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: _buildBubbleContent(context),
                    ),
                  ),
                  if (message.status == ChatMessageStatus.failed) ...[
                    const SizedBox(height: 4),
                    _FailureActionLine(
                      message: message,
                      onRetry: onRetry,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (isMe) ...[
            const SizedBox(width: 8),
            _MessageAvatar(
              path: message.senderAvatar,
              photo: photo,
              hidePhoto: hideAvatar,
            ),
          ],
        ],
      ),
    );
  }

  void _showMessageActions(BuildContext context) {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return;
    }

    final canDeleteWithApi = message.seqId != null;
    final hasDeleteHandler = onDeleteMessage != null;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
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
                if (message.isMe &&
                    message.seqId == null &&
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
                  enabled: canDeleteWithApi && hasDeleteHandler,
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: canDeleteWithApi && hasDeleteHandler
                        ? kChatAccentColor
                        : const Color(0xFF9AA0A6),
                  ),
                  title: Text(
                    'Delete Message',
                    style: TextStyle(
                      color: canDeleteWithApi && hasDeleteHandler
                          ? const Color(0xFF1A1C1E)
                          : const Color(0xFF9AA0A6),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: canDeleteWithApi
                      ? null
                      : const Text(
                          'Message is not sent yet',
                          style: TextStyle(
                            color: Color(0xFF7A8086),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                  onTap: canDeleteWithApi && hasDeleteHandler
                      ? () {
                          Navigator.pop(sheetContext);
                          onDeleteMessage!.call(message);
                        }
                      : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Color get _bubbleColor {
    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return const Color(0xFFE7E7EA);
    }

    if (message.isFailed) {
      return const Color(0xFFE6E6E8);
    }

    if (message.isMe) {
      return const Color(0xFFD8E8EF);
    }

    return const Color(0xFFF0F0F2);
  }

  BorderRadius get _bubbleRadius {
    final isMe = message.isMe;

    return BorderRadius.only(
      topLeft: const Radius.circular(16),
      topRight: const Radius.circular(16),
      bottomLeft: Radius.circular(isMe ? 16 : 5),
      bottomRight: Radius.circular(isMe ? 5 : 16),
    );
  }

  Widget _buildBubbleContent(BuildContext context) {
    final children = <Widget>[];

    if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
      children.add(const _DeletedMessageContent());
      children.add(const SizedBox(height: 5));
      children.add(
        _BubbleFooter(
          message: message,
          readReceiptsEnabled: readReceiptsEnabled,
        ),
      );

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
        ),
      );
      children.add(const SizedBox(height: 8));
    }

    if (message.kind == ChatMessageKind.voice) {
      children.add(
        _VoiceMessageContent(
          message: message,
          isPlaying: isPlayingVoice,
          onTap: () => onPlayVoice?.call(message),
        ),
      );
    } else if (message.kind == ChatMessageKind.attachment &&
        message.attachment != null) {
      children.add(
        _AttachmentCard(
          attachment: message.attachment!,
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
            style: const TextStyle(
              color: Color(0xFF384047),
              fontSize: 13.2,
              height: 1.34,
              fontWeight: FontWeight.w400,
            ),
          ),
        );
      }

      if (message.attachment != null) {
        if (children.isNotEmpty) {
          children.add(const SizedBox(height: 9));
        }

        children.add(
          _AssetInlineChip(
            attachment: message.attachment!,
            onDownload: onDownloadAttachment,
          ),
        );
      }
    }

    children.add(const SizedBox(height: 5));
    children.add(
      _BubbleFooter(
        message: message,
        readReceiptsEnabled: readReceiptsEnabled,
      ),
    );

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

  const _MessageAvatar({
    required this.path,
    this.photo,
    this.hidePhoto = false,
  });

  static const double _size = 30;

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
    return Container(
      width: _size,
      height: _size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFD8E4EB),
        shape: BoxShape.circle,
      ),
      child: const Icon(
        Icons.person_rounded,
        color: kChatAccentColor,
        size: 17,
      ),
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
            style: const TextStyle(
              color: Color(0xFF111315),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (message.senderUsername.isNotEmpty)
            TextSpan(
              text: ' ${message.senderUsername}'.trimRight(),
              style: const TextStyle(
                color: Color(0xFF6C7378),
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
      textAlign: TextAlign.left,
    );
  }
}

class _BubbleFooter extends StatelessWidget {
  final ChatMessage message;
  final bool readReceiptsEnabled;

  const _BubbleFooter({
    required this.message,
    this.readReceiptsEnabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final timeLabel = _formatTimestamp(
      message.createdAt,
      message.seqId == null,
    );

    final metaText = timeLabel;

    return Align(
      alignment: Alignment.bottomRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            metaText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _footerTextColor,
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
            ),
          ],
        ],
      ),
    );
  }

  Color get _footerTextColor {
    if (message.status == ChatMessageStatus.failed) {
      return const Color(0xFF8F2030);
    }

    return const Color(0xFF667178);
  }
}

class _MessageStatusIndicator extends StatelessWidget {
  final ChatMessageStatus status;
  final bool readReceiptsEnabled;

  const _MessageStatusIndicator({
    required this.status,
    this.readReceiptsEnabled = true,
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
  return const Icon(Icons.done_all_rounded, color: kChatAccentColor, size: 14);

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

  const _FailureActionLine({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final failureText = message.attachment?.uploadState == ChatUploadState.failed
        ? 'Upload failed'
        : 'Delivery failed';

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
    );
  }
}

class _DeletedMessageContent extends StatelessWidget {
  const _DeletedMessageContent();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.block_rounded,
          color: Color(0xFF6E7376),
          size: 17,
        ),
        SizedBox(width: 7),
        Text(
          'This message was deleted',
          style: TextStyle(
            color: Color(0xFF555B60),
            fontSize: 13,
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _BubbleReplyPreview extends StatelessWidget {
  final ChatReplyPreview reply;
  final bool isMe;

  const _BubbleReplyPreview({
    required this.reply,
    required this.isMe,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 160),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
      decoration: BoxDecoration(
        color: isMe
            ? Colors.white.withValues(alpha: 0.48)
            : Colors.white.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(10),
        border: const Border(
          left: BorderSide(
            color: kChatAccentColor,
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            reply.senderName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: kChatAccentColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            reply.previewText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF4E5960),
              fontSize: 11.3,
              height: 1.22,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _HighlightedMessageText extends StatelessWidget {
  final String text;
  final String searchQuery;
  final TextStyle style;

  const _HighlightedMessageText({
    required this.text,
    required this.searchQuery,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final query = searchQuery.trim();

    if (query.isEmpty) {
      return Text(text, style: style);
    }

    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();

    if (!lowerText.contains(lowerQuery)) {
      return Text(text, style: style);
    }

    final spans = <TextSpan>[];
    var start = 0;

    while (true) {
      final index = lowerText.indexOf(lowerQuery, start);

      if (index < 0) {
        spans.add(TextSpan(text: text.substring(start)));
        break;
      }

      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index)));
      }

      spans.add(
        TextSpan(
          text: text.substring(index, index + query.length),
          style: style.copyWith(
            backgroundColor: const Color(0xFFFFE08A),
            color: const Color(0xFF111315),
            fontWeight: FontWeight.w800,
          ),
        ),
      );

      start = index + query.length;
    }

    return RichText(
      text: TextSpan(
        style: style,
        children: spans,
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
        : attachment.fileName;

    return InkWell(
      onTap: onDownload,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFE2E3E6),
          borderRadius: BorderRadius.circular(8),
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
    this.onDownload,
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
          color: isMe ? const Color(0xFFD0E0E8) : const Color(0xFFE6E6E9),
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
                    attachment.fileName,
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
            if (isUploading || isFailed) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: isUploading ? attachment.uploadProgress : 0,
                  minHeight: 4,
                  backgroundColor: const Color(0xFFB9C4CA),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    isFailed ? kChatAccentColor : const Color(0xFF61747C),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                isFailed ? 'Upload failed' : 'Uploading...',
                style: TextStyle(
                  color: isFailed ? kChatAccentColor : const Color(0xFF68737A),
                  fontSize: 10.5,
                  fontWeight: isFailed ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VoiceMessageContent extends StatelessWidget {
  final ChatMessage message;
  final bool isPlaying;
  final VoidCallback onTap;

  const _VoiceMessageContent({
    required this.message,
    required this.isPlaying,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final attachment = message.attachment;
    final durationLabel = attachment?.readableDuration ?? '0:00';

    final uploadState = attachment?.uploadState ?? ChatUploadState.none;
    final isUploading = uploadState == ChatUploadState.uploading;
    final isFailed = uploadState == ChatUploadState.failed;

    final progress =
        (attachment?.uploadProgress ?? 0).clamp(0.0, 1.0).toDouble();

    final bars = <double>[8, 14, 18, 12, 22, 16, 10, 20, 13, 17, 9, 15];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(18),
              child: Icon(
                isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
                color: kChatAccentColor,
                size: 32,
              ),
            ),
            const SizedBox(width: 9),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (final height in bars)
                  Container(
                    width: 3,
                    height: height,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF67727A),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Text(
              durationLabel,
              style: const TextStyle(
                color: Color(0xFF4E5960),
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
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