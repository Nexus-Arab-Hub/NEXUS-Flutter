import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/chat_models.dart';
import '../models/message_format.dart';
import '../utils/text_direction.dart';

/// What a one-line chat preview is about, read from the stored preview text.
///
/// Previews are saved as plain text such as "🎤 Voice message · 0:06" or
/// "📷 Photo" (see [chatMediaPreviewLabel]); screens show them with a real
/// icon and in the app's language instead.
enum ChatPreviewKind { text, photo, video, voice, sticker, attachment, file, deleted }

@immutable
class ChatPreviewParts {
  const ChatPreviewParts(this.kind, [this.extra = '']);

  final ChatPreviewKind kind;

  /// Text kept after the label: the voice duration (" · 0:06"), a file
  /// name, or the whole message for [ChatPreviewKind.text].
  final String extra;

  static ChatPreviewParts parse(String raw) {
    final text = (chatMediaPreviewLabel(raw) ?? raw).trim();
    ChatPreviewParts? after(String prefix, ChatPreviewKind kind) =>
        text.startsWith(prefix)
            ? ChatPreviewParts(kind, text.substring(prefix.length))
            : null;
    return after('🎤 Voice message', ChatPreviewKind.voice) ??
        after('📷 Photo', ChatPreviewKind.photo) ??
        after('🎥 Video', ChatPreviewKind.video) ??
        after('🏷️ Sticker', ChatPreviewKind.sticker) ??
        after('📎 Attachment', ChatPreviewKind.attachment) ??
        (text.startsWith('📎 ')
            ? ChatPreviewParts(ChatPreviewKind.file, text.substring(2).trim())
            : null) ??
        (text == 'This message was deleted'
            ? const ChatPreviewParts(ChatPreviewKind.deleted)
            : null) ??
        ChatPreviewParts(ChatPreviewKind.text, MessageFormat.of(text).text);
  }

  IconData? get icon => switch (kind) {
    ChatPreviewKind.photo => Icons.photo_camera_outlined,
    ChatPreviewKind.video => Icons.videocam_outlined,
    ChatPreviewKind.voice => Icons.mic_none_rounded,
    ChatPreviewKind.sticker => Icons.sticky_note_2_outlined,
    ChatPreviewKind.attachment ||
    ChatPreviewKind.file => Icons.attach_file_rounded,
    ChatPreviewKind.deleted => Icons.block_rounded,
    ChatPreviewKind.text => null,
  };

  /// A line for where no icon can be drawn (a notification): the kind's
  /// emoji, then the words in the app's language.
  static String plainLine(String raw, AppLocalizations l10n) {
    final parts = parse(raw);
    final emoji = switch (parts.kind) {
      ChatPreviewKind.photo => '📷 ',
      ChatPreviewKind.video => '🎥 ',
      ChatPreviewKind.voice => '🎤 ',
      ChatPreviewKind.sticker => '🏷️ ',
      ChatPreviewKind.attachment || ChatPreviewKind.file => '📎 ',
      ChatPreviewKind.deleted || ChatPreviewKind.text => '',
    };
    return '$emoji${parts.labelIn(l10n)}';
  }

  /// The words to show, in the app's language.
  String label(BuildContext context) => labelIn(context.l10n);

  String labelIn(AppLocalizations l10n) {
    return switch (kind) {
      ChatPreviewKind.photo => l10n.previewPhoto,
      ChatPreviewKind.video => l10n.video,
      ChatPreviewKind.voice => '${l10n.previewVoiceMessage}$extra',
      ChatPreviewKind.sticker => l10n.sticker,
      ChatPreviewKind.attachment => l10n.attachment,
      ChatPreviewKind.file => fileNameForDisplay(extra),
      ChatPreviewKind.deleted => l10n.thisMessageWasDeleted,
      ChatPreviewKind.text => extra,
    };
  }
}

/// One line of chat preview: a vector icon for media (no emoji) and the
/// label in the app's language. Plain text is shown unchanged.
class ChatPreviewText extends StatelessWidget {
  const ChatPreviewText(
    this.raw, {
    super.key,
    required this.style,
    this.maxLines = 1,
    this.sender,
    this.textKey,
  });

  /// Who wrote it, shown before the message in the same line of text, so the
  /// name comes first in the message's own direction ("سارة: ..." reads from
  /// the right in the English app too).
  final String? sender;

  /// Key of the [Text] that holds [sender] and the message.
  final Key? textKey;

  final String raw;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final parts = ChatPreviewParts.parse(raw);
    final label = parts.label(context);
    final sender = this.sender;
    if (sender != null) return _withSender(context, sender, parts.icon, label);
    final text = ContentText(
      label,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final icon = parts.icon;
    if (icon == null) return text;
    final size = (style.fontSize ?? 14) + 2;
    return Row(
      children: [
        // Decorative: the label beside it says the same thing.
        ExcludeSemantics(
          child: Icon(icon, size: size, color: style.color),
        ),
        const SizedBox(width: 4),
        Flexible(child: text),
      ],
    );
  }

  Widget _withSender(
    BuildContext context,
    String sender,
    IconData? icon,
    String label,
  ) {
    final direction = contentDirection(context, label);
    // A name in the other direction is kept apart (isolated), so its colon
    // and a number after it stay where they belong.
    final name = (textDirectionOf(sender) ?? direction) == direction
        ? sender
        : '\u2068$sender\u2069';
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$name: '),
          if (icon != null)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: Icon(
                    icon,
                    size: (style.fontSize ?? 14) + 2,
                    color: style.color,
                  ),
                ),
              ),
            ),
          TextSpan(text: label),
        ],
      ),
      key: textKey,
      style: style,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textDirection: direction,
      textAlign: appStartAlign(context),
    );
  }
}
