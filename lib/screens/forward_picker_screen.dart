import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../models/chat_models.dart';
import '../models/text_match.dart';
import '../services/user_avatar_cache.dart';
import '../widgets/conversation_avatar.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../utils/text_direction.dart';

/// "Forward to…", like WhatsApp: recent chats with their photos, tap to
/// tick up to [maxTargets], then the round send button. Pops with the
/// chosen conversations (in the order they were ticked), or null.
class ForwardPickerScreen extends StatefulWidget {
  const ForwardPickerScreen({
    super.key,
    required this.loadChats,
    this.loadPhoto,
    this.maxTargets = 5,
    this.messageCount = 1,
  });

  /// The chats on this device (no network needed to pick).
  final Future<List<ChatConversation>> Function() loadChats;

  /// A person's profile photo (cache first). Null shows initials only.
  final Future<Uint8List?> Function(String userId)? loadPhoto;
  final int maxTargets;

  /// How many messages are being forwarded (shown under the title).
  final int messageCount;

  @override
  State<ForwardPickerScreen> createState() => _ForwardPickerScreenState();
}

class _ForwardPickerScreenState extends State<ForwardPickerScreen> {
  final TextEditingController _search = TextEditingController();
  final List<ChatConversation> _selected = [];
  final Map<String, Uint8List> _photos = {};
  List<ChatConversation>? _chats;
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.loadChats().then((chats) {
      if (!mounted) return;
      // Most recent first, like WhatsApp's "Recent chats".
      final sorted = List<ChatConversation>.of(chats)
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      setState(() => _chats = sorted);
      unawaited(_loadPhotos(sorted));
    }, onError: (Object _) {
      if (mounted) setState(() => _chats = const []);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Direct chats show the other person's photo; groups draw their own.
  Future<void> _loadPhotos(List<ChatConversation> chats) async {
    final userIds = {
      for (final chat in chats)
        if (chat.type == ChatType.direct)
          for (final member in chat.members)
            if (!member.isMe && member.userId.isNotEmpty) member.userId,
    };
    // Already in memory: shown in the first frame.
    final inMemory = <String, Uint8List>{
      for (final id in userIds) id: ?UserAvatarCache.instance.cachedPhotoFor(id),
    };
    if (inMemory.isNotEmpty && mounted) {
      setState(() => _photos.addAll(inMemory));
    }
    final load = widget.loadPhoto;
    if (load == null) return;
    await Future.wait(userIds.where((id) => !_photos.containsKey(id)).map(
      (id) async {
        final bytes = await load(id);
        if (!mounted || bytes == null || bytes.isEmpty) return;
        setState(() => _photos[id] = bytes);
      },
    ));
  }

  String _nameOf(ChatConversation chat) =>
      chat.name.trim().isEmpty ? context.l10n.conversation : chat.name;

  String? _subtitleOf(ChatConversation chat) {
    if (chat.isGroup) {
      return chat.members.isEmpty
          ? null
          : context.l10n.membersCount(chat.members.length);
    }
    final other = chat.members.where((m) => !m.isMe).firstOrNull;
    final username = other?.username.trim() ?? '';
    if (username.isEmpty) return null;
    return username.startsWith('@') ? username : '@$username';
  }

  bool _isSelected(ChatConversation chat) =>
      _selected.any((c) => c.id == chat.id);

  void _toggle(ChatConversation chat) {
    HapticFeedback.selectionClick();
    setState(() {
      final index = _selected.indexWhere((c) => c.id == chat.id);
      if (index >= 0) {
        _selected.removeAt(index);
        return;
      }
      if (_selected.length >= widget.maxTargets) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(context.l10n.forwardLimitReached(widget.maxTargets)),
          ));
        return;
      }
      _selected.add(chat);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            final chats = _chats;
            final visible = chats == null
                ? const <ChatConversation>[]
                : [
                    for (final chat in chats)
                      if (_query.isEmpty ||
                          containsSearchMatch(_nameOf(chat), _query))
                        chat,
                  ];
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                  child: Row(
                    children: [
                      NexusBackButton(
                        onPressed: () => Navigator.maybePop(context),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              context.l10n.forwardToTitle,
                              style: NexusText.title(p),
                            ),
                            Text(
                              _selected.isEmpty
                                  ? context.l10n
                                      .forwardingMessages(widget.messageCount)
                                  : context.l10n
                                      .forwardSelectedCount(_selected.length),
                              style: NexusText.cap(p),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: NexusInput(
                    controller: _search,
                    hintText: context.l10n.forwardSearchChats,
                    icon: Icons.search_rounded,
                    textInputAction: TextInputAction.search,
                    onChanged: (value) =>
                        setState(() => _query = value.trim()),
                  ),
                ),
                Expanded(
                  child: chats == null
                      ? const Center(child: NexusLoader())
                      : visible.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(32),
                                child: Text(
                                  chats.isEmpty
                                      ? context.l10n.forwardNoChats
                                      : context.l10n.forwardNoMatches,
                                  textAlign: TextAlign.center,
                                  style: NexusText.body(p),
                                ),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
                              itemCount: visible.length + 1,
                              itemBuilder: (context, index) {
                                if (index == 0) {
                                  return Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        12, 10, 12, 6),
                                    child: NexusOverLabel(
                                      context.l10n.forwardRecentChats,
                                    ),
                                  );
                                }
                                final chat = visible[index - 1];
                                return _ChatRow(
                                  key: ValueKey('forward-chat-${chat.id}'),
                                  chat: chat,
                                  name: _nameOf(chat),
                                  subtitle: _subtitleOf(chat),
                                  photo: directChatPhoto(chat, _photos),
                                  selected: _isSelected(chat),
                                  onTap: () => _toggle(chat),
                                );
                              },
                            ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: _selected.isEmpty
                      ? const SizedBox(width: double.infinity)
                      : _SendBar(
                          names: [for (final c in _selected) _nameOf(c)],
                          onSend: () => Navigator.pop(
                            context,
                            List<ChatConversation>.of(_selected),
                          ),
                        ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({
    super.key,
    required this.chat,
    required this.name,
    required this.subtitle,
    required this.photo,
    required this.selected,
    required this.onTap,
  });

  final ChatConversation chat;
  final String name;
  final String? subtitle;
  final Uint8List? photo;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Semantics(
      selected: selected,
      button: true,
      label: name,
      excludeSemantics: true,
      child: Material(
        color: selected ? p.accent.withValues(alpha: .10) : Colors.transparent,
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        child: InkWell(
          borderRadius: BorderRadius.circular(NexusRadius.lg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 52,
                  height: 52,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ConversationHeaderAvatar(
                        isGroup: chat.isGroup,
                        photo: photo,
                        name: name,
                        id: conversationToneKey(chat),
                        size: 52,
                      ),
                      // WhatsApp's tick on the photo.
                      PositionedDirectional(
                        end: -2,
                        bottom: -2,
                        child: AnimatedScale(
                          scale: selected ? 1 : 0,
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOutBack,
                          child: Container(
                            key: ValueKey('forward-check-${chat.id}'),
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: p.primary,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: p.isDark
                                    ? const Color(0xFF120A10)
                                    : Colors.white,
                                width: 2,
                              ),
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ContentText(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NexusText.strong(p),
                      ),
                      if (subtitle != null)
                        ContentText(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
    );
  }
}

/// The bar at the bottom: who it goes to, and the round send button.
class _SendBar extends StatelessWidget {
  const _SendBar({required this.names, required this.onSend});

  final List<String> names;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: NexusFloatingSurface(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  names.join(', '),
                  key: const ValueKey('forward-names'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NexusText.strong(p),
                ),
              ),
              const SizedBox(width: 10),
              Semantics(
                button: true,
                label: context.l10n.send,
                excludeSemantics: true,
                child: Material(
                  color: p.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const ValueKey('forward-send'),
                    customBorder: const CircleBorder(),
                    onTap: onSend,
                    child: const SizedBox(
                      width: 52,
                      height: 52,
                      child: Icon(
                        Icons.send_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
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
