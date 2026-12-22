import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/user_avatar_cache.dart';
import 'nexus_ui/nexus_ui.dart';
import '../utils/user_messages.dart';
import '../l10n/l10n.dart';
import '../utils/text_direction.dart';

/// Searches users by username or email (ChatService.searchUsers).
typedef UserSearch = Future<List<ChatUserSummary>> Function(String query);

/// Adds [users] to the conversation in ONE request (ChatService.addUsers
/// with the users' real ids). Throws on failure; the thrown message is
/// shown to the user.
typedef AddConversationMembers = Future<void> Function(
    List<ChatUserSummary> users);

/// Bottom sheet for adding people to a group: classmates are listed at
/// once, search finds anyone else; tap people to pick them (round check +
/// face in the strip), then "Add n people".
///
/// * The ids sent to the server are always the `id`s of listed people —
///   never typed, built or guessed.
/// * Searches are debounced, and a response is applied only if it belongs
///   to the latest query, so a slow old request can't overwrite newer
///   results.
/// * The current user is hidden; existing members are listed as "Already
///   in the group" and can't be picked.
/// * No extra "Are you sure?" step: picking is the choice and the button
///   says exactly what will happen; a mistake is undone with Remove.
/// * Closes with the added people on success, or null if dismissed.
class AddConversationMemberSheet extends StatefulWidget {
  const AddConversationMemberSheet({
    super.key,
    required this.search,
    required this.onAdd,
    required this.existingMemberIds,
    this.currentUserId,
    this.debounce = const Duration(milliseconds: 350),
    this.loadUserPhoto,
    this.loadSuggestions,
  });

  final UserSearch search;
  final AddConversationMembers onAdd;

  /// Ids of people already in the conversation.
  final Set<String> existingMemberIds;

  /// The signed-in user (never offered).
  final String? currentUserId;

  final Duration debounce;

  /// Profile photo bytes for a user id; defaults to the shared
  /// [UserAvatarCache].
  final Future<Uint8List?> Function(String userId)? loadUserPhoto;

  /// People suggested before typing (classmates). Null: none.
  final Future<List<ChatUserSummary>> Function()? loadSuggestions;

  /// Shortest query that is sent to the server.
  static const int minQueryLength = 2;

  @override
  State<AddConversationMemberSheet> createState() =>
      _AddConversationMemberSheetState();
}

enum _Phase { idle, loading, results, empty, error }

class _AddConversationMemberSheetState
    extends State<AddConversationMemberSheet> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;

  /// Bumped for every search and on every edit; a response whose number is
  /// no longer current is discarded.
  int _searchSeq = 0;

  _Phase _phase = _Phase.idle;
  List<ChatUserSummary> _results = const [];
  String _lastQuery = '';
  String? _searchError;

  bool _adding = false;
  String? _addError;

  /// Picked people, in the order they were picked.
  final List<ChatUserSummary> _picked = [];
  List<ChatUserSummary> _suggestions = const [];

  /// Photos of users shown as results, loaded once per user.
  final Map<String, Uint8List> _photos = {};
  final Set<String> _photoRequested = {};

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
  }

  Future<void> _loadSuggestions() async {
    final load = widget.loadSuggestions;
    if (load == null) return;
    List<ChatUserSummary> people;
    try {
      people = await load();
    } catch (_) {
      return; // suggestions are a convenience; search still works
    }
    if (!mounted) return;
    final visible = [
      for (final u in people)
        if (u.id.isNotEmpty && !_isSelf(u)) u,
    ]..sort((a, b) => (_isExisting(a) ? 1 : 0) - (_isExisting(b) ? 1 : 0));
    setState(() => _suggestions = visible);
    unawaited(_loadPhotos(visible.take(20).toList()));
  }

  bool _isPicked(ChatUserSummary user) => _picked.any((u) => u.id == user.id);

  void _toggle(ChatUserSummary user) {
    if (_adding || _isExisting(user) || _isSelf(user)) return;
    setState(() {
      _addError = null;
      if (_isPicked(user)) {
        _picked.removeWhere((u) => u.id == user.id);
      } else {
        _picked.add(user);
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  bool _isExisting(ChatUserSummary user) => widget.existingMemberIds.any(
    (id) => id.toLowerCase() == user.id.toLowerCase(),
  );

  bool _isSelf(ChatUserSummary user) =>
      widget.currentUserId != null &&
      widget.currentUserId!.isNotEmpty &&
      widget.currentUserId!.toLowerCase() == user.id.toLowerCase();

  void _onChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();

    // Any edit invalidates searches that are still in flight.
    _searchSeq++;

    if (query.length < AddConversationMemberSheet.minQueryLength) {
      setState(() {
        _phase = _Phase.idle;
        _results = const [];
        _searchError = null;
        _addError = null;
      });
      return;
    }

    setState(() => _addError = null);
    _debounce = Timer(widget.debounce, () => _runSearch(query));
  }

  Future<void> _runSearch(String query) async {
    final seq = ++_searchSeq;
    _lastQuery = query;
    setState(() {
      _phase = _Phase.loading;
      _searchError = null;
    });

    try {
      final found = await widget.search(query);
      if (!mounted || seq != _searchSeq) return; // stale response

      final seen = <String>{};
      final visible = <ChatUserSummary>[
        for (final user in found)
          if (user.id.isNotEmpty && !_isSelf(user) && seen.add(user.id)) user,
      ];

      setState(() {
        _results = visible;
        _phase = visible.isEmpty ? _Phase.empty : _Phase.results;
      });
      unawaited(_loadPhotos(visible));
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = const [];
        _phase = _Phase.error;
        _searchError = _messageOf(e);
      });
    }
  }

  Future<void> _loadPhotos(List<ChatUserSummary> users) async {
    final load = widget.loadUserPhoto ?? UserAvatarCache.instance.photoFor;
    await Future.wait([
      for (final user in users)
        if (_photoRequested.add(user.id))
          load(user.id).then((bytes) {
            if (!mounted || bytes == null || bytes.isEmpty) return;
            setState(() => _photos[user.id] = bytes);
          }),
    ]);
  }

  static String _messageOf(Object error) => userMessageFor(error);

  String _label(ChatUserSummary user) =>
      user.displayName.trim().isNotEmpty ? user.displayName : user.username;

  Future<void> _submit() async {
    if (_adding || _picked.isEmpty) return;
    final people = List<ChatUserSummary>.of(_picked);
    setState(() {
      _adding = true;
      _addError = null;
    });

    try {
      await widget.onAdd(people);
      if (!mounted) return;
      Navigator.pop(context, people);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _adding = false;
        _addError = _messageOf(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Don't dismiss mid-request: the result of the add must be reported.
      canPop: !_adding,
      child: NexusSheetPanel(
        heightFactor: .8,
        child: Builder(builder: (context) {
          final p = NexusScope.of(context);
          return Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NexusSheetHeader(
                  title: context.l10n.addPeopleTitle,
                  onClose: _adding ? null : () => Navigator.maybePop(context),
                ),
                const SizedBox(height: 14),
                _buildSearchField(p),
                if (_picked.isNotEmpty) _buildPickedStrip(p),
                const SizedBox(height: 6),
                if (_phase == _Phase.loading)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(NexusRadius.xs),
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      color: p.primary,
                      backgroundColor: Colors.transparent,
                    ),
                  )
                else
                  const SizedBox(height: 2),
                if (_addError != null) _buildBanner(_addError!),
                Flexible(child: _buildBody(p)),
                const SizedBox(height: 10),
                NexusButton(
                  key: const ValueKey('add-members-submit'),
                  label: _picked.isEmpty
                      ? context.l10n.addPeopleTitle
                      : context.l10n.addPeopleCount(_picked.length),
                  leadingIcon: Icons.person_add_alt_1_rounded,
                  loading: _adding,
                  onPressed: _picked.isEmpty || _adding ? null : _submit,
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildSearchField(NexusPalette p) {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: p.inputFocusFill,
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        border: Border.all(color: p.focusBorder, width: 2),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: p.accent),
          const SizedBox(width: 10),
          Expanded(
            child: TypingDirection(
              controller: _controller,
              builder: (_, typingDirection) => TextField(
                textDirection: typingDirection,
              key: const ValueKey('add-member-search'),
              controller: _controller,
              enabled: !_adding,
              autofocus: true,
              cursorColor: p.focusBorder,
              textInputAction: TextInputAction.search,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: p.ink,
              ),
              decoration: InputDecoration(
                hintText: context.l10n.searchByUsernameOrEmail,
                hintStyle: TextStyle(color: p.ink3, fontSize: 15),
                border: InputBorder.none,
                isDense: true,
              ),
              onChanged: _onChanged,
              onSubmitted: (value) {
                final query = value.trim();
                if (query.length >=
                    AddConversationMemberSheet.minQueryLength) {
                  _debounce?.cancel();
                  _runSearch(query);
                }
              },
            )),
          ),
          if (_controller.text.isNotEmpty && !_adding)
            InkWell(
              key: const ValueKey('add-member-clear'),
              onTap: () {
                _controller.clear();
                _onChanged('');
              },
              child: Icon(Icons.close_rounded, size: 18, color: p.ink3),
            ),
        ],
      ),
    );
  }

  Widget _buildBanner(String message) {
    return Padding(
      key: const ValueKey('add-member-error'),
      padding: const EdgeInsets.only(top: 10),
      child: NexusStatusStrip(
        text: message,
        tone: NexusTone.danger,
        icon: Icons.error_outline_rounded,
      ),
    );
  }

  Widget _buildBody(NexusPalette p) {
    switch (_phase) {
      case _Phase.idle:
        final local = _localMatches();
        if (local.isNotEmpty) return _buildList(p, people: local);
        return _message(
          p,
          _controller.text.trim().isEmpty && _suggestions.isEmpty
              ? '${context.l10n.tapPeopleToAdd}\n'
                  '${context.l10n.typeAtLeastChars(AddConversationMemberSheet.minQueryLength)}'
              : context.l10n.typeAtLeastChars(
                  AddConversationMemberSheet.minQueryLength),
        );
      case _Phase.loading:
        return _results.isEmpty
            ? _message(p, context.l10n.searching)
            : _buildList(p, dimmed: true);
      case _Phase.empty:
        return _message(p, context.l10n.noUsersFoundFor(_lastQuery));
      case _Phase.error:
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _searchError ?? context.l10n.couldNotSearchUsers,
                textAlign: TextAlign.center,
                style: NexusText.small(p),
              ),
              const SizedBox(height: 12),
              NexusButton(
                key: const ValueKey('add-member-retry'),
                label: context.l10n.retry,
                leadingIcon: Icons.refresh_rounded,
                tone: NexusButtonTone.soft,
                compact: true,
                onPressed: () => _runSearch(_lastQuery),
              ),
            ],
          ),
        );
      case _Phase.results:
        return _buildList(p);
    }
  }

  Widget _message(NexusPalette p, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 24, 12, 16),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: NexusText.small(p).copyWith(height: 1.4),
        ),
      );

  /// Suggestions narrowed by what is typed (any length, no network).
  List<ChatUserSummary> _localMatches() {
    final q = _controller.text.trim().toLowerCase();
    if (q.isEmpty) return _suggestions;
    return _suggestions
        .where((u) =>
            u.displayName.toLowerCase().contains(q) ||
            u.username.toLowerCase().contains(q) ||
            u.roleHint.toLowerCase().contains(q))
        .toList();
  }

  /// Faces of the picked people; tap one to unpick.
  Widget _buildPickedStrip(NexusPalette p) {
    return SizedBox(
      key: const ValueKey('add-members-picked'),
      height: 44,
      child: ListView.separated(
        padding: const EdgeInsets.only(top: 8),
        scrollDirection: Axis.horizontal,
        itemCount: _picked.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final u = _picked[i];
          final label = _label(u);
          return Semantics(
            button: true,
            label: context.l10n.removeFromSelection(label),
            excludeSemantics: true,
            child: InputChip(
              avatar: _avatar(u, 24),
              label: Text(label.split(' ').first),
              onDeleted: _adding ? null : () => _toggle(u),
              onPressed: _adding ? null : () => _toggle(u),
              deleteIconColor: p.ink2,
              backgroundColor: p.soft,
              side: BorderSide(color: p.glassBorder),
              labelStyle: TextStyle(
                color: p.ink,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
              visualDensity: VisualDensity.compact,
            ),
          );
        },
      ),
    );
  }

  Widget _avatar(ChatUserSummary user, double size) {
    final label = _label(user).replaceAll('@', '').trim();
    final photo = _photos[user.id];
    return NexusPersonAvatar(
      initials: label.isEmpty ? '?' : nexusInitials(label),
      tone: nexusToneFor(user.id),
      size: size,
      image: photo == null ? null : Image.memory(photo, fit: BoxFit.cover),
    );
  }

  Widget _buildList(
    NexusPalette p, {
    bool dimmed = false,
    List<ChatUserSummary>? people,
  }) {
    final list = people ?? _results;
    return Opacity(
      opacity: dimmed ? 0.5 : 1,
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(height: 4),
        itemBuilder: (context, index) {
          final user = list[index];
          final existing = _isExisting(user);
          final picked = _isPicked(user);
          final label = _label(user);
          final enabled = !existing && !_adding;
          final sub = existing
              ? context.l10n.alreadyInGroup
              : [
                  if (user.username.isNotEmpty && user.displayName.isNotEmpty)
                    user.username,
                  if (user.roleHint.trim().isNotEmpty) user.roleHint,
                ].join(' · ');

          return Semantics(
            key: ValueKey('add-member-${user.id}'),
            button: true,
            enabled: enabled,
            selected: picked,
            child: Opacity(
              opacity: existing ? .55 : 1,
              child: Material(
                color: picked ? p.soft : Colors.transparent,
                borderRadius: BorderRadius.circular(NexusRadius.md),
                child: InkWell(
                  borderRadius: BorderRadius.circular(NexusRadius.md),
                  onTap: enabled ? () => _toggle(user) : null,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 10, 8),
                    child: Row(
                      children: [
                        _avatar(user, 42),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NexusText.strong(p),
                              ),
                              if (sub.isNotEmpty)
                                Text(
                                  sub,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NexusText.small(p),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (existing)
                          Icon(Icons.check_circle_rounded,
                              size: 22, color: p.ink3)
                        else
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: picked ? p.primary : Colors.transparent,
                              border: Border.all(
                                color: picked ? p.primary : p.inputBorder,
                                width: 2,
                              ),
                            ),
                            child: picked
                                ? const Icon(Icons.check_rounded,
                                    size: 15, color: Colors.white)
                                : null,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
