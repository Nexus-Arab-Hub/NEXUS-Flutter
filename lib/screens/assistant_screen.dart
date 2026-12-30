import 'dart:async';

import 'package:flutter/foundation.dart' show Uint8List, ValueListenable;
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/chat_models.dart';
import '../services/assistant_service.dart';
import '../services/assistant_attachment.dart';
import '../services/user_avatar_cache.dart';
import '../widgets/assistant_markdown.dart';
import '../widgets/conversation_avatar.dart';
import '../services/chat_service.dart';
import '../services/qwen_service.dart';
import '../services/user_search_ranking.dart';
import '../utils/text_direction.dart';
import '../widgets/nexus_ui/nexus_ui.dart';

typedef _Turn = ({
  String prompt,
  List<String> mentions,
  List<({String name, IconData icon})> attachments,
  String? reply,
});

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({
    super.key,
    this.service,
    this.loadChats,
    this.pickAttachments,
  });

  final AssistantService? service;
  final Future<List<AssistantAttachment>> Function(AssistantSource)?
  pickAttachments;
  final Future<List<ChatConversation>> Function()? loadChats;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  late final AssistantService _service = widget.service ?? QwenService();
  QwenFailure? _failure;

  Future<bool> _configure(QwenService service, {bool edit = false}) async {
    final l = context.l10n;
    try {
      await service.restoreToken();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.assistantUnavailable)));
      }
      return false;
    }
    if (!mounted) return false;
    if (!edit && service.configured) return true;
    var key = '';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.qwenKey),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.qwenNotice),
            TextField(
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: true,
              decoration: InputDecoration(labelText: l.qwenKey),
              onChanged: (value) => key = value.trim(),
            ),
          ],
        ),
        actions: [
          if (service.configured)
            TextButton(
              onPressed: () {
                key = '';
                Navigator.pop(context, true);
              },
              child: Text(l.remove),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (key.isNotEmpty) Navigator.pop(context, true);
            },
            child: Text(l.qwenUse),
          ),
        ],
      ),
    );
    if (!mounted || accepted != true) return false;
    try {
      await service.saveToken(key);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.assistantUnavailable)));
      }
      return false;
    }
    if (!mounted) return false;
    _sessionId = null;
    return service.configured;
  }

  late final _draft = TextEditingController()..addListener(_trackMention);
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _mentions = <String, String>{};
  final _turns = <_Turn>[];
  String? _sessionId;
  bool _failed = false;
  bool _configuring = false;
  String _state = '';
  bool get _busy => _turns.isNotEmpty && _turns.last.reply == null;

  @override
  void dispose() {
    if (widget.service == null) _service.dispose();
    _partial.dispose();
    _draft.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  final _partial = ValueNotifier('');
  final _attachments = <AssistantAttachment>[];
  List<ChatConversation>? _chats;
  Map<String, String> _handles = const {};
  String? _query;
  int _start = 0, _end = 0;
  bool _loading = false, _loadFailed = false, _picking = false;

  void _trackMention() {
    if (!_service.supportsChatMentions) return;
    final sel = _draft.selection;
    final prefix = sel.isValid && sel.isCollapsed
        ? _draft.text.substring(0, sel.start)
        : '';
    final query = RegExp(
      r'(?:^|\s)@([^@\n]{0,48})$',
    ).firstMatch(prefix)?.group(1);
    if (query != null) {
      _start = sel.start - query.length - 1;
      _end = sel.start;
      if (_chats == null && !_loading && !_loadFailed) unawaited(_load());
    }
    if (mounted && query != _query) setState(() => _query = query);
  }

  Future<void> _load() async {
    _loading = true;
    _loadFailed = false;
    try {
      if (widget.loadChats == null) {
        final cached = await ChatService.shared.getCachedConversations();
        if (!mounted) return;
        if (cached.isNotEmpty) {
          final handles = await _loadHandles(cached);
          if (!mounted) return;
          setState(() {
            _chats = cached;
            _handles = handles;
          });
        }
      }
      final chats =
          await (widget.loadChats ?? ChatService.shared.fetchConversations)();
      final handles = widget.loadChats == null
          ? await _loadHandles(chats)
          : const <String, String>{};
      if (mounted) {
        setState(() {
          _chats = chats;
          _handles = handles;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      _loading = false;
    }
  }

  Future<Map<String, String>> _loadHandles(List<ChatConversation> chats) async {
    final ids = <String>{
      for (final chat in chats)
        for (final member in chat.members)
          if (member.userId.trim().isNotEmpty) member.userId.trim(),
    };
    final result = <String, String>{};
    if (ids.isEmpty) return result;
    try {
      final users = await ChatService.shared.usersDao.getUsersByIds(
        ids.toList(),
      );
      for (final entry in users.entries) {
        final raw = (entry.value.username ?? '').trim();
        if (raw.isNotEmpty) {
          result[entry.key] = raw.replaceFirst(RegExp(r'^@+'), '');
        }
      }
    } catch (_) {}
    return result;
  }

  void _mention() {
    final pos = _draft.selection.isValid
        ? _draft.selection.start
        : _draft.text.length;
    final token = pos > 0 && _draft.text[pos - 1].trim().isNotEmpty
        ? ' @'
        : '@';
    _draft.value = TextEditingValue(
      text: _draft.text.replaceRange(pos, pos, token),
      selection: TextSelection.collapsed(offset: pos + token.length),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  Widget _suggestions() {
    final l = context.l10n;
    if (_chats == null) {
      return _loadFailed
          ? TextButton(
              onPressed: () {
                setState(() => _loadFailed = false);
                _load();
              },
              child: Text(l.retry),
            )
          : const LinearProgressIndicator();
    }
    final choices = <_MentionChoice>[];
    for (final chat in _chats!) {
      if (chat.id.isEmpty || _mentions.containsKey(chat.id)) continue;
      if (chat.isGroup) {
        choices.add(
          _MentionChoice(
            chat: chat,
            name: chat.name.trim().isEmpty ? l.group : chat.name.trim(),
            handle: '',
            isGroup: true,
          ),
        );
      } else {
        final peer = chat.members
            .where((m) => !m.isMe && m.userId.trim().isNotEmpty)
            .firstOrNull;
        var name = chat.name.trim();
        if (peer != null && peer.displayName.trim().isNotEmpty) {
          name = peer.displayName.trim();
        }
        if (name.isEmpty) name = l.conversation;
        final rawHandle = peer == null
            ? ''
            : (peer.username.trim().isNotEmpty
                  ? peer.username.trim()
                  : (_handles[peer.userId] ?? ''));
        choices.add(
          _MentionChoice(
            chat: chat,
            name: name,
            handle: rawHandle.replaceFirst(RegExp(r'^@+'), ''),
            isGroup: false,
            peerId: peer?.userId,
          ),
        );
      }
    }
    final query = _query!.trim();
    final matches = query.isEmpty
        ? choices
        : matchPeople(
            query,
            choices,
            of: (choice) => (
              name: choice.name,
              username: choice.handle,
              workspace: choice.isGroup ? l.group : '',
            ),
          );
    if (matches.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(10),
        child: Text(
          _chats!.isEmpty ? l.assistantEmptyChat : l.assistantNoChats,
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      itemCount: matches.length,
      itemBuilder: (context, i) {
        final choice = matches[i];
        return ListTile(
          dense: true,
          leading: _MentionAvatar(
            isGroup: choice.isGroup,
            userId: choice.peerId,
            name: choice.name,
            id: choice.chat.id,
          ),
          title: ContentText(
            choice.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            choice.isGroup
                ? l.group
                : choice.handle.isNotEmpty
                ? '@${choice.handle}'
                : l.direct,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () {
            _draft.value = _draft.value.replaced(
              TextRange(start: _start, end: _end),
              '',
            );
            setState(() {
              _mentions[choice.chat.id] = choice.name;
              _failed = false;
              _query = null;
            });
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _focus.requestFocus(),
            );
          },
        );
      },
    );
  }

  Future<void> _attach() async {
    final allowVideo = await AssistantAttachment.videoSupported();
    if (!mounted || _busy || _picking) return;
    final l = context.l10n;
    final source = await showNexusActionSheet<AssistantSource>(
      context,
      title: l.attachTitle,
      actions: [
        NexusSheetAction(
          value: AssistantSource.gallery,
          icon: Icons.photo_library_outlined,
          label: l.attachGallery,
          caption: allowVideo ? l.attachGalleryCaption : l.assistantPhotos,
        ),
        NexusSheetAction(
          value: AssistantSource.file,
          icon: Icons.description_outlined,
          label: l.attachDocument,
          caption: 'PDF, TXT, CSV, JSON',
          tone: NexusTone.amber,
        ),
        if (_service.supportsChatMentions)
          NexusSheetAction(
            value: AssistantSource.mention,
            icon: Icons.alternate_email_rounded,
            label: l.assistantMention,
          ),
      ],
    );
    if (!mounted || source == null) return;
    if (source == AssistantSource.mention) {
      _mention();
      return;
    }
    setState(() => _picking = true);
    try {
      final pick = widget.pickAttachments;
      final files = pick != null
          ? await pick(source)
          : await AssistantAttachment.pick(source, allowVideo: allowVideo);
      if (!mounted) return;
      final all = [..._attachments, ...files];
      if (all.fold<int>(0, (n, a) => n + a.parts.length) > 8 ||
          all.fold<int>(0, (n, f) => n + f.size) >
              AssistantAttachment.maxBytes) {
        throw const FormatException();
      }
      setState(() {
        _attachments.addAll(files);
        _failed = false;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.assistantFileError)));
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _send() async {
    final prompt = _draft.text.trim().isEmpty && _attachments.isNotEmpty
        ? context.l10n.assistantDescribe
        : _draft.text.trim();
    if (_busy || _configuring || prompt.isEmpty) return;
    final service = _service;
    if (service is QwenService && !service.configured) {
      _configuring = true;
      final ready = await _configure(service);
      _configuring = false;
      if (!mounted || !ready) return;
    }
    final uploads = List<AssistantAttachment>.of(_attachments);
    final turn = (
      prompt: prompt,
      mentions: _mentions.values.toList(),
      attachments: [
        for (final a in uploads)
          (
            name: a.name,
            icon: a.video
                ? Icons.movie_outlined
                : a.image
                ? Icons.image_outlined
                : Icons.description_outlined,
          ),
      ],
      reply: null,
    );
    final ids = _mentions.keys.toList();
    final draftBefore = _draft.text;
    _partial.value = '';
    _state = '';
    setState(() {
      _failed = false;
      _turns.add(turn);
      _draft.clear();
      _query = null;
    });
    _focus.unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    try {
      final result = await _service.send(
        prompt: prompt,
        conversationIds: ids,
        attachments: uploads,
        onStatus: (state) {
          if (mounted) setState(() => _state = state);
        },
        onPartial: (value) {
          if (mounted) _partial.value = value;
        },
        sessionId: _sessionId,
      );
      if (!mounted) return;
      setState(() {
        _sessionId = result.sessionId;
        _turns.last = (
          prompt: prompt,
          mentions: turn.mentions,
          attachments: turn.attachments,
          reply: result.reply,
        );
        _draft.clear();
        _mentions.clear();
        _attachments.clear();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (error == QwenFailure.cancelled ||
            error == QwenFailure.expiredSession ||
            error == QwenFailure.timedOut) {
          _sessionId = null;
        }
        _turns.removeLast();
        _failed = error != QwenFailure.cancelled;
        _failure = error is QwenFailure ? error : null;
        if (_draft.text.isEmpty && draftBefore.isNotEmpty) {
          _draft.value = TextEditingValue(
            text: draftBefore,
            selection: TextSelection.collapsed(offset: draftBefore.length),
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.assistantTitle),
        actions: [
          if (_service case QwenService service)
            IconButton(
              tooltip: l.qwenKey,
              icon: const Icon(Icons.key_rounded),
              onPressed: _busy ? null : () => _configure(service, edit: true),
            ),
          if (_turns.isNotEmpty)
            IconButton(
              tooltip: l.assistantNew,
              icon: const Icon(Icons.edit_square),
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _sessionId = null;
                      _turns.clear();
                      _mentions.clear();
                      _attachments.clear();
                      _draft.clear();
                      _failed = false;
                    }),
            ),
        ],
      ),
      body: NexusBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Expanded(
                    child: _turns.isEmpty
                        ? _welcome(context)
                        : ListView.builder(
                            controller: _scroll,
                            reverse: true,
                            padding: const EdgeInsets.all(16),
                            itemCount: _turns.length,
                            itemBuilder: (context, i) => _Exchange(
                              _turns[_turns.length - 1 - i],
                              _partial,
                              _state,
                            ),
                          ),
                  ),
                  if (_failed)
                    Padding(
                      key: const ValueKey('assistant-error'),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        switch (_failure) {
                          QwenFailure.interrupted => l.chatInterrupted,
                          QwenFailure.denied => l.qwenDenied,
                          QwenFailure.context => l.qwenContext,
                          QwenFailure.limit => l.qwenLimit,
                          QwenFailure.vision => l.assistantVision,
                          QwenFailure.unsupportedFile => l.assistantFileError,
                          QwenFailure.expiredSession =>
                            l.assistantSessionExpired,
                          QwenFailure.busySession => l.assistantSessionBusy,
                          QwenFailure.timedOut => l.chatInterrupted,
                          null ||
                          QwenFailure.cancelled => l.assistantUnavailable,
                        },
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (!_busy && _query != null)
                    Padding(
                      key: const ValueKey('assistant-suggestions'),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TextFieldTapRegion(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight:
                                ((MediaQuery.sizeOf(context).height -
                                            MediaQuery.viewInsetsOf(
                                              context,
                                            ).bottom) *
                                        .36)
                                    .clamp(92, 265),
                          ),
                          child: Material(
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(20),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Text(
                                        l.assistantMention,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.labelLarge,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: l.close,
                                      onPressed: () {
                                        setState(() => _query = null);
                                        _focus.requestFocus();
                                      },
                                      icon: const Icon(Icons.close, size: 18),
                                    ),
                                  ],
                                ),
                                Flexible(child: _suggestions()),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_picking)
                    const LinearProgressIndicator(
                      key: ValueKey('assistant-picking'),
                    ),
                  if (!_busy && _attachments.any((a) => a.video))
                    Text(
                      l.assistantFrames,
                      key: const ValueKey('assistant-frames-note'),
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  if (!_busy &&
                      (_mentions.isNotEmpty || _attachments.isNotEmpty))
                    SizedBox(
                      key: const ValueKey('assistant-chips'),
                      height: 52,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final a in _attachments)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: InputChip(
                                avatar: _attachmentIcon(a),
                                label: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 155,
                                  ),
                                  child: Text(
                                    a.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                onDeleted: () => setState(() {
                                  _attachments.remove(a);
                                  _failed = false;
                                }),
                              ),
                            ),
                          for (final entry in _mentions.entries)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: InputChip(
                                label: Text('@${entry.value}'),
                                onDeleted: () =>
                                    setState(() => _mentions.remove(entry.key)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Padding(
                    key: const ValueKey('assistant-composer'),
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Material(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(26),
                      elevation: 2,
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: l.attachTitle,
                            onPressed: _busy || _picking ? null : _attach,
                            icon: const Icon(Icons.add_rounded, size: 28),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _draft,
                              focusNode: _focus,
                              readOnly: _busy,
                              textDirection: textDirectionOf(_draft.text),
                              minLines: 1,
                              maxLines: 4,
                              onChanged: (_) => setState(() => _failed = false),
                              decoration: InputDecoration(
                                hintText: l.assistantPrompt,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                              ),
                            ),
                          ),
                          if (_busy && _service is QwenService)
                            IconButton.filled(
                              tooltip: l.cancel,
                              onPressed: _service.cancel,
                              icon: const Icon(Icons.stop_rounded),
                            )
                          else
                            IconButton.filled(
                              tooltip: _failed ? l.retry : l.send,
                              onPressed:
                                  _busy ||
                                      _picking ||
                                      (_draft.text.trim().isEmpty &&
                                          _attachments.isEmpty)
                                  ? null
                                  : _send,
                              icon: Icon(
                                _failed
                                    ? Icons.refresh
                                    : Icons.arrow_upward_rounded,
                              ),
                            ),
                        ],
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

  Widget _welcome(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              size: 44,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              l.assistantWelcome,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              _service.supportsChatMentions
                  ? l.assistantGuide
                  : l.assistantChatGuide,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (_service.supportsChatMentions && _draft.text.isEmpty)
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  for (final suggestion in [
                    l.assistantSummary,
                    l.assistantActions,
                  ])
                    ActionChip(
                      label: Text(suggestion),
                      onPressed: () {
                        setState(() => _draft.text = suggestion);
                        if (_mentions.isEmpty) {
                          _mention();
                        } else {
                          _focus.requestFocus();
                        }
                      },
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Exchange extends StatelessWidget {
  const _Exchange(this.turn, this.partial, this.state);
  final String state;
  final ValueListenable<String> partial;
  final _Turn turn;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Container(
            margin: const EdgeInsetsDirectional.only(start: 36),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final a in turn.attachments)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(a.icon, size: 22),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(a.name, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                if (turn.mentions.isNotEmpty)
                  Text(
                    turn.mentions.map((name) => '@$name').join(' · '),
                    style: TextStyle(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ContentText(
                  turn.prompt,
                  alignToApp: false,
                  style: TextStyle(color: colors.onPrimaryContainer),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.auto_awesome_rounded, size: 20, color: colors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: turn.reply == null
                  ? ValueListenableBuilder<String>(
                      valueListenable: partial,
                      builder: (context, text, _) => text.isEmpty
                          ? _Waiting(state)
                          : AssistantMarkdown(text),
                    )
                  : AssistantMarkdown(turn.reply!),
            ),
          ],
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

Widget _attachmentIcon(AssistantAttachment a) {
  if (!a.image && !a.video) {
    return const Icon(Icons.description_outlined, size: 22);
  }
  return ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: Image.memory(
      a.parts.first,
      width: 32,
      height: 32,
      cacheWidth: 80,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
    ),
  );
}

class _Waiting extends StatefulWidget {
  const _Waiting(this.phase);
  final String phase;
  @override
  State<_Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<_Waiting> {
  int _step = 0;
  late final Timer _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) => setState(() => _step++),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final captions = [
      l.assistantReading,
      l.assistantThinking,
      l.assistantPreparing,
    ];
    final text = widget.phase == 'generating'
        ? l.assistantThinking
        : widget.phase == 'preparing'
        ? l.assistantPreparing
        : _step == 0
        ? l.assistantSending
        : captions[(_step - 1) % captions.length];
    final theme = Theme.of(context);
    return Row(
      key: const ValueKey('assistant-typing'),
      mainAxisSize: MainAxisSize.min,
      children: [
        const _TypingDots(),
        const SizedBox(width: 10),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: Text(
            text,
            key: ValueKey(text),
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Builder(
              builder: (context) {
                final phase = (_controller.value + i / 3) % 1.0;
                final opacity = 0.25 + 0.75 * (1 - (2 * phase - 1).abs());
                return Opacity(
                  opacity: opacity,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _MentionChoice {
  const _MentionChoice({
    required this.chat,
    required this.name,
    required this.handle,
    required this.isGroup,
    this.peerId,
  });

  final ChatConversation chat;
  final String name;
  final String handle;
  final bool isGroup;
  final String? peerId;
}

class _MentionAvatar extends StatelessWidget {
  const _MentionAvatar({
    required this.isGroup,
    required this.userId,
    required this.name,
    required this.id,
  });

  final bool isGroup;
  final String? userId;
  final String name;
  final String id;

  @override
  Widget build(BuildContext context) {
    if (isGroup || userId == null || userId!.trim().isEmpty) {
      return ConversationHeaderAvatar(
        isGroup: isGroup,
        photo: null,
        name: name,
        id: id,
      );
    }
    final cache = UserAvatarCache.instance;
    final uid = userId!.trim();
    return FutureBuilder<Uint8List?>(
      future: cache.photoFor(uid),
      initialData: cache.cachedPhotoFor(uid),
      builder: (context, snapshot) => ConversationHeaderAvatar(
        isGroup: false,
        photo: snapshot.data,
        name: name,
        id: id,
      ),
    );
  }
}
