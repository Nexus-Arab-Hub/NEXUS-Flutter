import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HapticFeedback, KeyDownEvent, KeyEvent;

import '../core/theme/app_typography.dart';
import '../models/chat_models.dart';
import '../models/message_format.dart';
import '../services/voice_draft_store.dart';
import 'change_bounce.dart';
import 'composer_format_bar.dart';
import 'nexus_ui/nexus_ui.dart';
import 'sticker_icon.dart';
import 'chat_preview_text.dart';
import '../l10n/l10n.dart';
import '../utils/message_formatting.dart';
import '../utils/text_direction.dart';

class ConversationComposer extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ChatReplyPreview? replyingTo;

  /// The field holds a sent message being edited ([editingText] = its text
  /// before): the send button saves it, and nothing else can be sent.
  final bool editing;
  final String editingText;
  final VoidCallback? onCancelEdit;
  final int pendingOfflineCount;
  final bool isRecording;
  final Duration recordingDuration;

  /// A paused voice message: shown in place of the field, to listen to,
  /// continue, delete or send.
  final VoiceDraft? voiceDraft;

  /// A call, or leaving the chat, paused it (not the pause button).
  final bool voiceDraftPausedByItself;
  final bool voiceDraftPlaying;

  /// Null while it was not started.
  final ValueListenable<Duration>? voiceDraftPosition;
  final VoidCallback? onPlayVoiceDraft;
  final ValueListenable<List<double>>? recordingLevels;
  final VoidCallback onSendText;
  final VoidCallback onCancelReply;
  final VoidCallback? onOpenReply;
  final VoidCallback onRetryAll;
  final VoidCallback? onAttachmentPressed;

  /// Opens the sticker and emoji panel, or goes back to the keyboard while
  /// it is open ([panelOpen]).
  final VoidCallback? onStickerPressed;
  final bool panelOpen;
  final Future<void> Function()? onStartVoiceRecording;
  final Future<void> Function()? onPauseVoiceRecording;
  final Future<void> Function()? onCancelVoiceRecording;
  final Future<void> Function()? onSendVoiceRecording;

  const ConversationComposer({
    super.key,
    required this.controller,
    this.focusNode,
    required this.replyingTo,
    this.editing = false,
    this.editingText = '',
    this.onCancelEdit,
    required this.pendingOfflineCount,
    required this.isRecording,
    this.recordingDuration = Duration.zero,
    this.voiceDraft,
    this.voiceDraftPausedByItself = false,
    this.voiceDraftPlaying = false,
    this.voiceDraftPosition,
    this.onPlayVoiceDraft,
    this.recordingLevels,
    required this.onSendText,
    required this.onCancelReply,
    this.onOpenReply,
    required this.onRetryAll,
    this.onAttachmentPressed,
    this.onStickerPressed,
    this.panelOpen = false,
    this.onStartVoiceRecording,
    this.onPauseVoiceRecording,
    this.onCancelVoiceRecording,
    this.onSendVoiceRecording,
  });

  @override
  State<ConversationComposer> createState() => _ConversationComposerState();
}

class _ConversationComposerState extends State<ConversationComposer> {
  late final FocusNode _focusNode;
  late final bool _ownsFocusNode;

  // ---- Hold to record (as in WhatsApp) ----
  // Hold the mic: it records while held. Release sends; slide up locks it
  // (then the bar with delete / send); slide towards the start cancels.
  static const lockDistance = 70.0;
  static const cancelDistance = 110.0;
  static const _minHeld = Duration(milliseconds: 800);

  static final Animatable<double> _actionIconScale = Tween<double>(
    begin: .6,
    end: 1,
  ).chain(CurveTween(curve: Curves.easeOut));
  bool _holding = false;
  Offset _holdOrigin = Offset.zero;
  Offset _holdDelta = Offset.zero;
  bool _releasedBeforeStart = false;

  /// How far the finger moved towards the start of the line (left in an
  /// English layout, right in Arabic), never negative.
  double get _towardsStart {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return (rtl ? _holdDelta.dx : -_holdDelta.dx).clamp(0.0, double.infinity);
  }

  double get _upwards => (-_holdDelta.dy).clamp(0.0, double.infinity);

  void _onHoldStart(LongPressStartDetails details) {
    final start = widget.onStartVoiceRecording;
    if (start == null || _hasText || widget.editing || widget.isRecording) {
      return;
    }
    setState(() {
      _holding = true;
      _holdOrigin = details.globalPosition;
      _holdDelta = Offset.zero;
      _releasedBeforeStart = false;
    });
    start();
  }

  // Moves and the release are read by a Listener around the whole composer:
  // the mic button itself is replaced by the recording bar while held.
  void _onPointerMove(PointerMoveEvent event) {
    if (!_holding) return;
    setState(() => _holdDelta = event.position - _holdOrigin);
    if (_upwards >= lockDistance) {
      // Locked: keeps recording hands-free, with delete and send.
      setState(() => _holding = false);
      HapticFeedback.selectionClick();
    } else if (_towardsStart >= cancelDistance) {
      setState(() => _holding = false);
      HapticFeedback.mediumImpact();
      widget.onCancelVoiceRecording?.call();
    }
  }

  void _onPointerUp(PointerEvent _) {
    if (!_holding) return;
    setState(() => _holding = false);
    if (!widget.isRecording) {
      // Released before the microphone started: drop it once it does.
      _releasedBeforeStart = true;
      return;
    }
    if (widget.recordingDuration < _minHeld) {
      // Too short to be a message (a quick tap-and-hold): say how it works.
      widget.onCancelVoiceRecording?.call();
      _showHoldHint();
      return;
    }
    widget.onSendVoiceRecording?.call();
  }

  void _onPointerCancel(PointerEvent _) {
    if (!_holding) return;
    setState(() => _holding = false);
    // The phone took the touch away (a call covering the screen): keep it.
    if (widget.isRecording) {
      widget.onPauseVoiceRecording?.call();
    } else {
      _releasedBeforeStart = true;
    }
  }

  void _showHoldHint() {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l10n.holdToRecord),
          duration: const Duration(seconds: 2),
        ),
      );
  }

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
    if (!oldWidget.isRecording && widget.isRecording && _releasedBeforeStart) {
      _releasedBeforeStart = false;
      widget.onCancelVoiceRecording?.call();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showHoldHint();
      });
    }
    if (oldWidget.isRecording && !widget.isRecording && _holding) {
      _holding = false;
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

  // ---- Text formatting ----
  bool _formatBarOpen = false;

  /// On a wide screen the field has room for a button; on a phone the bar
  /// opens from the menu of the text, next to Copy and Paste.
  static const _roomForFormatButton = 600.0;

  void _format(TextFormat format) {
    final value = widget.controller.value;
    final changed = toggleFormat(value, format);
    if (changed != value) widget.controller.value = changed;
    if (!_focusNode.hasFocus) _focusNode.requestFocus();
  }

  void _setFormatBar(bool open) {
    setState(() => _formatBarOpen = open);
    if (open && !_focusNode.hasFocus) _focusNode.requestFocus();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final format = FormatShortcuts.of(event);
    if (format == null) return KeyEventResult.ignored;
    // Kept down, the key does not switch it on and off.
    if (event is KeyDownEvent) {
      final selection = widget.controller.selection;
      final lines =
          selection.isValid &&
          selection
              .textInside(widget.controller.text)
              .trim()
              .contains('\n');
      _format(
        format == TextFormat.code && lines ? TextFormat.codeBlock : format,
      );
    }
    return KeyEventResult.handled;
  }

  void _sendText() {
    final value = widget.controller.value;
    final finished = finishFormats(value);
    if (finished != value) widget.controller.value = finished;
    widget.onSendText();
  }

  Widget _textMenu(BuildContext context, EditableTextState field) {
    final label = context.l10n.textFormatting;
    void open() {
      field.hideToolbar();
      _setFormatBar(true);
    }

    if (SystemContextMenu.isSupportedByField(field)) {
      return SystemContextMenu.editableText(
        editableTextState: field,
        items: [
          ...SystemContextMenu.getDefaultItems(field),
          IOSSystemContextMenuItemCustom(title: label, onPressed: open),
        ],
      );
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: field.contextMenuAnchors,
      buttonItems: [
        ...field.contextMenuButtonItems,
        ContextMenuButtonItem(label: label, onPressed: open),
      ],
    );
  }

  VoidCallback? get _mainAction {
    if (_hasText) return _sendText;

    if (widget.editing || widget.onStartVoiceRecording == null) {
      return null;
    }

    return () {
      widget.onStartVoiceRecording!.call();
    };
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.pendingOfflineCount > 0)
              _PendingOfflineBanner(
                pendingCount: widget.pendingOfflineCount,
                onRetryAll: widget.onRetryAll,
              ),
            _SmoothHeight(child: _contextBar(context)),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: widget.isRecording && _holding
                  ? _HoldRecordingBar(
                      key: const ValueKey('recording-hold'),
                      duration: widget.recordingDuration,
                      levels: widget.recordingLevels,
                      slide: _towardsStart / cancelDistance,
                      lift: _upwards / lockDistance,
                    )
                  // A sent message being edited needs the field; the draft
                  // is back after it.
                  : widget.isRecording ||
                        (widget.voiceDraft != null && !widget.editing)
                  ? _RecordingControlsBar(
                      key: const ValueKey('recording-controls'),
                      composer: widget,
                    )
                  : _buildNormalComposer(context),
            ),
          ],
        ),
      ),
    );
  }

  /// The message being edited or replied to, above the field.
  Widget? _contextBar(BuildContext context) {
    if (widget.editing) {
      return _ComposerContextBar(
        key: const ValueKey('composer-editing'),
        icon: Icons.edit_outlined,
        title: context.l10n.editingMessage,
        preview: widget.editingText,
        cancelTooltip: context.l10n.cancelEdit,
        onCancel: () => widget.onCancelEdit?.call(),
      );
    }
    final reply = widget.replyingTo;
    if (reply == null) return null;
    return _ComposerContextBar(
      icon: Icons.reply_rounded,
      title: reply.isMe
          ? context.l10n.replyingToYou
          : reply.senderName.trim().isEmpty
          ? context.l10n.replyingToMessage
          : context.l10n.replyingTo(reply.senderName),
      preview: reply.previewText,
      cancelTooltip: context.l10n.cancelReply,
      onCancel: widget.onCancelReply,
      onOpen: widget.onOpenReply,
    );
  }

  Widget _buildNormalComposer(BuildContext context) {
    final p = NexusScope.of(context);
    final actionSize = IconButton.styleFrom(minimumSize: const Size.square(48));
    final actionIcon = widget.editing
        ? Icons.check_rounded
        : _hasText
        ? Icons.send_rounded
        : Icons.mic_rounded;

    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: NexusFloatingSurface(
            borderColor: _focusNode.hasFocus || widget.panelOpen
                ? p.focusBorder
                : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (widget.onStickerPressed != null && !widget.editing)
                  IconButton(
                    tooltip: widget.panelOpen
                        ? context.l10n.showKeyboard
                        : context.l10n.stickersAndEmoji,
                    style: actionSize,
                    onPressed: widget.onStickerPressed,
                    icon: widget.panelOpen
                        ? Icon(Icons.keyboard_outlined, color: p.ink2)
                        : StickerIcon(color: p.ink2),
                  ),
                Expanded(
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: _onKey,
                    child: TextField(
                    controller: widget.controller,
                    focusNode: _focusNode,
                    inputFormatters: const [FormatTypingFormatter()],
                    contextMenuBuilder: _textMenu,
                    minLines: 1,
                    maxLines: 5,
                    cursorColor: p.focusBorder,
                    textInputAction: TextInputAction.newline,
                    // Follows what is typed: Arabic is right-to-left even
                    // in the English app (null keeps the app's direction).
                    textDirection: textDirectionOf(widget.controller.text),
                    style: AppTypography.message(p.ink),
                    decoration: InputDecoration(
                      hintText: context.l10n.message,
                      hintStyle: TextStyle(color: p.ink3),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsetsDirectional.fromSTEB(
                        widget.onStickerPressed == null || widget.editing
                            ? 14
                            : 0,
                        14,
                        widget.onAttachmentPressed == null || widget.editing
                            ? 14
                            : 0,
                        14,
                      ),
                    ),
                    onSubmitted: (_) {
                      if (_hasText) _sendText();
                    },
                  ),
                  ),
                ),
                if (MediaQuery.sizeOf(context).width >= _roomForFormatButton)
                  IconButton(
                    key: const ValueKey('open-format-bar'),
                    tooltip: context.l10n.textFormatting,
                    isSelected: _formatBarOpen,
                    style: actionSize,
                    onPressed: () => _setFormatBar(!_formatBarOpen),
                    icon: Icon(
                      Icons.text_format_rounded,
                      color: _formatBarOpen ? p.accent : p.ink2,
                    ),
                  ),
                if (widget.onAttachmentPressed != null && !widget.editing)
                  IconButton(
                    tooltip: context.l10n.attachFile,
                    style: actionSize,
                    onPressed: widget.onAttachmentPressed,
                    icon: Icon(Icons.attach_file_rounded, color: p.ink2),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        // The mic turns into the send arrow, and back. Kept out here: the
        // button below is a new one each time, as only one has a tooltip.
        ChangeBounce<IconData>(
          value: actionIcon,
          scale: _actionIconScale,
          duration: const Duration(milliseconds: 140),
          builder: (context, scale) => GestureDetector(
          key: const ValueKey('composer-mic-hold'),
          // Hold to record; a tap still starts the hands-free recording.
          onLongPressStart: _hasText || widget.editing ? null : _onHoldStart,
          // The mic is one named button; the IconButton's own nameless one
          // is left out.
          child: Semantics(
          button: !_hasText && !widget.editing ? true : null,
          enabled: !_hasText && !widget.editing ? _mainAction != null : null,
          onTap: !_hasText && !widget.editing ? _mainAction : null,
          excludeSemantics: !_hasText && !widget.editing,
          label: !_hasText && !widget.editing
              ? '${context.l10n.recordVoiceMessage}. ${context.l10n.holdToRecord}'
              : null,
          child: SizedBox.square(
          dimension: 48,
          child: IconButton.filled(
            // The mic has no tooltip: a tooltip's own long press would
            // win over hold-to-record. Its name is on the Semantics above.
            tooltip: widget.editing
                ? context.l10n.saveEdit
                : _hasText
                ? context.l10n.sendMessage
                : null,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(48),
              backgroundColor: p.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: _mainAction,
            icon: ScaleTransition(scale: scale, child: Icon(actionIcon)),
          ),
        ),
        ),
        ),
        ),
      ],
    );
    // Part of the field: using the bar does not take the cursor out of it.
    return TextFieldTapRegion(
      key: const ValueKey('normal-composer'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_formatBarOpen)
            ComposerFormatBar(
              value: widget.controller.value,
              onFormat: _format,
              onClose: () => _setFormatBar(false),
            ),
          row,
        ],
      ),
    );
  }
}

/// Lets the bar above the field open and close instead of jumping.
class _SmoothHeight extends StatelessWidget {
  const _SmoothHeight({required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final child = this.child ?? const SizedBox(width: double.infinity);
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}

/// While the mic is held: the timer and live wave, "‹ Slide to cancel"
/// following the finger, and a lock above the mic that rises as the finger
/// slides up (as in WhatsApp).
class _HoldRecordingBar extends StatelessWidget {
  const _HoldRecordingBar({
    super.key,
    required this.duration,
    required this.levels,
    required this.slide,
    required this.lift,
  });

  final Duration duration;
  final ValueListenable<List<double>>? levels;

  /// 0..1 of the way to cancelling / to locking.
  final double slide;
  final double lift;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final s = slide.clamp(0.0, 1.0), l = lift.clamp(0.0, 1.0);
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GlassSurface(
          radius: 26,
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          blurSigma: 24,
          child: Row(
            children: [
              const _PulseDot(),
              const SizedBox(width: 8),
              Text(
                '$minutes:$seconds',
                style: TextStyle(
                  color: p.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Opacity(
                  opacity: 1 - s * .85,
                  child: Transform.translate(
                    offset: Offset((rtl ? 1 : -1) * s * 40, 0),
                    child: Row(
                      key: const ValueKey('slide-to-cancel'),
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          rtl
                              ? Icons.chevron_right_rounded
                              : Icons.chevron_left_rounded,
                          color: p.ink3,
                          size: 20,
                        ),
                        Flexible(
                          child: Text(
                            context.l10n.slideToCancel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.ink2, fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // The held mic, a little larger (as in WhatsApp).
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5484D),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFE5484D).withValues(alpha: .35),
                      blurRadius: 14,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: const Icon(Icons.mic_rounded, color: Colors.white),
              ),
            ],
          ),
        ),
        // The lock, above the mic: rises and closes as the finger goes up.
        PositionedDirectional(
          end: 8,
          bottom: 66 + l * 26,
          child: Semantics(
            label: context.l10n.slideUpToLock,
            child: Container(
              key: const ValueKey('hold-lock'),
              width: 40,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: p.isDark ? const Color(0xFF23262B) : Colors.white,
                borderRadius: BorderRadius.circular(NexusRadius.lg),
                border: Border.all(color: p.glassBorder),
                boxShadow: const [
                  BoxShadow(color: Color(0x22000000), blurRadius: 8),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    l >= .6 ? Icons.lock_rounded : Icons.lock_open_rounded,
                    size: 20,
                    color: l >= .6 ? p.primary : p.ink2,
                  ),
                  const SizedBox(height: 2),
                  Icon(Icons.keyboard_arrow_up_rounded, size: 18, color: p.ink3),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A voice message being recorded hands-free, or paused. Above: its time and
/// waveform (paused: with play). Below: delete, pause / continue, send.
class _RecordingControlsBar extends StatelessWidget {
  const _RecordingControlsBar({super.key, required this.composer});

  final ConversationComposer composer;

  static String _label(Duration duration) {
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final l10n = context.l10n;
    final danger = nexusToneColors(NexusTone.danger, p);
    final draft = composer.isRecording ? null : composer.voiceDraft;
    final timeStyle = TextStyle(
      color: p.ink,
      fontSize: 15,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (draft != null && composer.voiceDraftPausedByItself)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                l10n.recordingPausedAndSaved,
                key: const ValueKey('recording-paused-note'),
                textAlign: TextAlign.center,
                style: NexusText.cap(p),
              ),
            ),
          ),
        GlassSurface(
          radius: 26,
          padding: const EdgeInsets.all(8),
          blurSigma: 24,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: draft != null
                    ? _draftRow(context, draft, timeStyle)
                    : Row(
                        children: [
                          const SizedBox(width: 10),
                          const _PulseDot(),
                          const SizedBox(width: 8),
                          Semantics(
                            label: l10n.recordingVoiceMessage,
                            child: Text(
                              _label(composer.recordingDuration),
                              style: timeStyle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: composer.recordingLevels == null
                                ? const SizedBox(height: 28)
                                : ValueListenableBuilder<List<double>>(
                                    valueListenable: composer.recordingLevels!,
                                    builder: (context, samples, _) =>
                                        _LiveWave(samples: samples),
                                  ),
                          ),
                          const SizedBox(width: 10),
                        ],
                      ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: l10n.cancelRecording,
                    onPressed: composer.onCancelVoiceRecording,
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                    ),
                    icon: Icon(Icons.delete_outline_rounded, color: danger.fg),
                  ),
                  IconButton(
                    key: const ValueKey('pause-or-continue-recording'),
                    tooltip: draft != null
                        ? l10n.continueRecording
                        : l10n.pauseRecording,
                    onPressed: draft != null
                        ? composer.onStartVoiceRecording
                        : composer.onPauseVoiceRecording,
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                      side: BorderSide(color: danger.fg, width: 1.5),
                    ),
                    icon: Icon(
                      draft != null ? Icons.mic_rounded : Icons.pause_rounded,
                      color: danger.fg,
                    ),
                  ),
                  NexusBrandIconButton(
                    icon: Icons.send_rounded,
                    tooltip: l10n.sendVoiceMessage,
                    size: 48,
                    onPressed: composer.onSendVoiceRecording == null
                        ? null
                        : () => composer.onSendVoiceRecording!(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _draftRow(BuildContext context, VoiceDraft draft, TextStyle time) {
    final p = NexusScope.of(context);
    final playing = composer.voiceDraftPlaying;
    return ValueListenableBuilder<Duration>(
      valueListenable:
          composer.voiceDraftPosition ??
          const AlwaysStoppedAnimation(Duration.zero),
      builder: (context, position, _) => Row(
        // Play, then the wave from left to right, as in the messages.
        textDirection: TextDirection.ltr,
        children: [
          IconButton(
            tooltip: playing
                ? context.l10n.pauseVoiceMessage
                : context.l10n.playVoiceMessage,
            onPressed: composer.onPlayVoiceDraft,
            style: IconButton.styleFrom(minimumSize: const Size.square(48)),
            icon: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: p.isDark ? p.softInk : p.primary,
              size: 28,
            ),
          ),
          Expanded(
            child: _DraftWave(
              bars: draft.waveform ?? const [],
              played: draft.duration == Duration.zero
                  ? 0
                  : position.inMilliseconds / draft.duration.inMilliseconds,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            _label(position > Duration.zero ? position : draft.duration),
            style: time,
          ),
          const SizedBox(width: 10),
        ],
      ),
    );
  }
}

/// The whole recording's waveform; the played part is stronger.
class _DraftWave extends StatelessWidget {
  const _DraftWave({required this.bars, required this.played});

  final List<double> bars;
  final double played;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final color = p.isDark ? p.softInk : p.primary;
    // A steady line when the microphone gave no levels.
    final shown = bars.isEmpty ? List.filled(24, 0.0) : bars;
    return SizedBox(
      key: const ValueKey('voice-draft-waveform'),
      height: 28,
      child: Row(
        textDirection: TextDirection.ltr,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < shown.length; i++)
            Flexible(
              child: Container(
                width: 3,
                height: 3 + 23 * shown[i].clamp(0.0, 1.0),
                decoration: BoxDecoration(
                  color: color.withValues(
                    alpha: (i + .5) / shown.length <= played ? 1 : .4,
                  ),
                  borderRadius: BorderRadius.circular(NexusRadius.xs),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Red recording dot with a soft ping.
class _PulseDot extends StatelessWidget {
  const _PulseDot();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 14,
      height: 14,
      child: LoopAnimation(
        duration: const Duration(milliseconds: 1400),
        builder: (context, t, _) => Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 6 + 8 * t,
              height: 6 + 8 * t,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFE5484D).withValues(alpha: .35 * (1 - t)),
              ),
            ),
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFE5484D),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Recent microphone peaks, with the newest sample on the right.
class _LiveWave extends StatelessWidget {
  const _LiveWave({required this.samples});

  final List<double> samples;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final color = p.isDark ? p.softInk : p.primary;
    return SizedBox(
      height: 28,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = (constraints.maxWidth / 5).floor().clamp(0, samples.length);
          return Row(
            key: const ValueKey('live-recording-waveform'),
            textDirection: TextDirection.ltr,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (final level in samples.skip(samples.length - count))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: Container(
                    width: 3,
                    height: 2 + 24 * level,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .8),
                      borderRadius: BorderRadius.circular(NexusRadius.xs),
                    ),
                  ),
                ),
            ],
          );
        },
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
    final p = NexusScope.of(context);
    final c = nexusToneColors(NexusTone.amber, p);
    return Container(
      key: const ValueKey('pending-offline-banner'),
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 4, 0),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(NexusRadius.lg),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final sentence = context.l10n.pendingOfflineCount(pendingCount);
          final label = context.l10n.retryAll;
          final style = AppTypography.asSans(
            const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          );
          final words = Row(
            children: [
              Icon(Icons.cloud_off_outlined, color: c.fg, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(sentence, style: style.copyWith(color: c.fg)),
              ),
            ],
          );
          final button = TextButton(
            onPressed: onRetryAll,
            style: TextButton.styleFrom(
              foregroundColor: p.accent,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              textStyle: style,
            ),
            child: Text(label, textAlign: TextAlign.center),
          );
          // Side by side while the sentence needs two lines at most there;
          // with larger text the button goes under it. The button's own
          // words are never squeezed into a narrow column.
          final room =
              box.maxWidth - 28 - 20 - singleLineWidth(context, label, style);
          if (singleLineWidth(context, sentence, style) <= room * 1.7) {
            return Row(children: [Expanded(child: words), button]);
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 8, end: 10),
                child: words,
              ),
              // Its words line up with the sentence.
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 18),
                child: button,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Above the field: the message being replied to or edited.
class _ComposerContextBar extends StatelessWidget {
  final IconData icon;
  final String title;
  final String preview;
  final String cancelTooltip;
  final VoidCallback onCancel;
  final VoidCallback? onOpen;

  const _ComposerContextBar({
    super.key,
    required this.icon,
    required this.title,
    required this.preview,
    required this.cancelTooltip,
    required this.onCancel,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Color.alphaBlend(p.soft, p.ground),
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(NexusRadius.lg),
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(10, 7, 4, 7),
                  child: Row(
                    children: [
                      Icon(icon, color: p.accent, size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.cap(p).copyWith(color: p.accent),
                            ),
                            ChatPreviewText(
                              preview,
                              style: NexusText.cap(p),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: onCancel,
              style: IconButton.styleFrom(minimumSize: const Size.square(48)),
              icon: Icon(Icons.close_rounded, size: 18, color: p.ink2),
              tooltip: cancelTooltip,
            ),
          ],
        ),
      ),
    );
  }
}
