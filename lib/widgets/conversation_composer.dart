import 'package:flutter/material.dart';

import '../models/chat_models.dart';

class ConversationComposer extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ChatReplyPreview? replyingTo;
  final int pendingOfflineCount;
  final bool isRecording;
  final Duration recordingDuration;
  final VoidCallback onSendText;
  final VoidCallback onCancelReply;
  final VoidCallback onRetryAll;
  final VoidCallback? onAttachmentPressed;
  final Future<void> Function()? onStartVoiceRecording;
  final Future<void> Function()? onCancelVoiceRecording;
  final Future<void> Function()? onSendVoiceRecording;

  const ConversationComposer({
    super.key,
    required this.controller,
    this.focusNode,
    required this.replyingTo,
    required this.pendingOfflineCount,
    required this.isRecording,
    this.recordingDuration = Duration.zero,
    required this.onSendText,
    required this.onCancelReply,
    required this.onRetryAll,
    this.onAttachmentPressed,
    this.onStartVoiceRecording,
    this.onCancelVoiceRecording,
    this.onSendVoiceRecording,
  });

  @override
  State<ConversationComposer> createState() => _ConversationComposerState();
}

class _ConversationComposerState extends State<ConversationComposer> {
  late final FocusNode _focusNode;
  late final bool _ownsFocusNode;

  bool get _hasText => widget.controller.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();

    _ownsFocusNode = widget.focusNode == null;
    _focusNode = widget.focusNode ?? FocusNode();

    widget.controller.addListener(_handleStateChanged);
    _focusNode.addListener(_handleStateChanged);
  }

  @override
  void didUpdateWidget(covariant ConversationComposer oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleStateChanged);
      widget.controller.addListener(_handleStateChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleStateChanged);
    _focusNode.removeListener(_handleStateChanged);

    if (_ownsFocusNode) {
      _focusNode.dispose();
    }

    super.dispose();
  }

  void _handleStateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  VoidCallback? get _mainAction {
    if (_hasText) {
      return widget.onSendText;
    }

    if (widget.onStartVoiceRecording == null) {
      return null;
    }

    return () {
      widget.onStartVoiceRecording!.call();
    };
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFFAF9FC),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.pendingOfflineCount > 0)
              _PendingOfflineBanner(
                pendingCount: widget.pendingOfflineCount,
                onRetryAll: widget.onRetryAll,
              ),
            if (widget.replyingTo != null)
              _ComposerReplyPreview(
                reply: widget.replyingTo!,
                onCancel: widget.onCancelReply,
              ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: widget.isRecording
                  ? _RecordingControlsBar(
                      key: const ValueKey('recording-controls'),
                      duration: widget.recordingDuration,
                      onCancel: widget.onCancelVoiceRecording,
                      onSend: widget.onSendVoiceRecording,
                    )
                  : _buildNormalComposer(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNormalComposer() {
    final actionIcon = _hasText ? Icons.send_rounded : Icons.mic_rounded;
    final tooltip = _hasText ? 'Send message' : 'Record voice message';

    return Container(
      key: const ValueKey('normal-composer'),
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      decoration: const BoxDecoration(
        color: Color(0xFFFAF9FC),
        border: Border(
          top: BorderSide(
            color: Color(0xFFE2E2E5),
            width: 1,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(
            width: 38,
            height: 38,
            child: IconButton(
              onPressed: widget.onAttachmentPressed,
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                backgroundColor: kChatAccentColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(
                Icons.attach_file_rounded,
                color: Colors.white,
                size: 20,
              ),
              tooltip: 'Attach file',
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              constraints: const BoxConstraints(minHeight: 38),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFE3E3E6),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _focusNode.hasFocus
                      ? kChatAccentColor
                      : Colors.transparent,
                  width: _focusNode.hasFocus ? 1.4 : 0,
                ),
              ),
              child: TextField(
                controller: widget.controller,
                focusNode: _focusNode,
                minLines: 1,
                maxLines: 5,
                cursorColor: kChatAccentColor,
                textInputAction: TextInputAction.newline,
                style: const TextStyle(
                  color: Color(0xFF1A1C1E),
                  fontSize: 14,
                  height: 1.35,
                  fontWeight: FontWeight.w400,
                ),
                decoration: const InputDecoration(
                  hintText: 'Write a message...',
                  hintStyle: TextStyle(
                    color: Color(0xFF73777A),
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 10),
                ),
                onSubmitted: (_) {
                  if (_hasText) {
                    widget.onSendText();
                  }
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 38,
            height: 38,
            child: IconButton(
              onPressed: _mainAction,
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                backgroundColor: kChatAccentColor,
                disabledBackgroundColor: kChatAccentColor.withValues(alpha: 0.55),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: Icon(
                actionIcon,
                color: Colors.white,
                size: 19,
              ),
              tooltip: tooltip,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordingControlsBar extends StatelessWidget {
  final Duration duration;
  final Future<void> Function()? onCancel;
  final Future<void> Function()? onSend;

  const _RecordingControlsBar({
    super.key,
    required this.duration,
    required this.onCancel,
    required this.onSend,
  });

  String get _durationLabel {
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      decoration: const BoxDecoration(
        color: Color(0xFFFAF9FC),
        border: Border(
          top: BorderSide(
            color: Color(0xFFE2E2E5),
            width: 1,
          ),
        ),
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFFF1EDEF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: kChatAccentColor.withValues(alpha: 0.22),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: IconButton(
                onPressed: onCancel == null
                    ? null
                    : () {
                        onCancel!.call();
                      },
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFFFE7EA),
                  disabledBackgroundColor: const Color(0xFFFFE7EA),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: kChatAccentColor,
                  size: 20,
                ),
                tooltip: 'Cancel recording',
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 9,
              height: 9,
              decoration: const BoxDecoration(
                color: Colors.red,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.mic_rounded,
              color: kChatAccentColor,
              size: 18,
            ),
            const SizedBox(width: 6),
            Text(
              _durationLabel,
              style: const TextStyle(
                color: Color(0xFF1A1C1E),
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Recording voice message...',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(0xFF687078),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 36,
              child: ElevatedButton.icon(
                onPressed: onSend == null
                    ? null
                    : () {
                        onSend!.call();
                      },
                icon: const Icon(
                  Icons.send_rounded,
                  size: 16,
                ),
                label: const Text('Send'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kChatAccentColor,
                  disabledBackgroundColor: kChatAccentColor.withValues(alpha: 0.55),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingOfflineBanner extends StatelessWidget {
  final int pendingCount;
  final VoidCallback onRetryAll;

  const _PendingOfflineBanner({
    required this.pendingCount,
    required this.onRetryAll,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      margin: const EdgeInsets.fromLTRB(14, 6, 14, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFD8EAF2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            color: kChatAccentColor,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$pendingCount pending offline messages',
              style: const TextStyle(
                color: Color(0xFF3D464B),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          TextButton(
            onPressed: onRetryAll,
            style: TextButton.styleFrom(
              backgroundColor: kChatAccentColor,
              foregroundColor: Colors.white,
              minimumSize: const Size(74, 28),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('Retry all'),
          ),
        ],
      ),
    );
  }
}

class _ComposerReplyPreview extends StatelessWidget {
  final ChatReplyPreview reply;
  final VoidCallback onCancel;

  const _ComposerReplyPreview({
    required this.reply,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 6, 14, 2),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF3F7),
        borderRadius: BorderRadius.circular(12),
        border: const Border(
          left: BorderSide(
            color: kChatAccentColor,
            width: 4,
          ),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.reply_rounded,
            color: kChatAccentColor,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reply.senderName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kChatAccentColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  reply.previewText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF556066),
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onCancel,
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.close_rounded,
              size: 18,
              color: Color(0xFF556066),
            ),
            tooltip: 'Cancel reply',
          ),
        ],
      ),
    );
  }
}
