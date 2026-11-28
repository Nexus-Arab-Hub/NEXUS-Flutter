import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/user_avatar_cache.dart';
import 'nexus_ui/nexus_ui.dart';
import '../utils/user_messages.dart';
import '../l10n/l10n.dart';

/// Searches users by username or email (ChatService.searchUsers).
typedef UserSearch = Future<List<ChatUserSummary>> Function(String query);

/// Adds [user] to the conversation (ChatService.addUsers with the user's
/// real id). Throws on failure; the thrown message is shown to the user.
typedef AddConversationMember = Future<void> Function(ChatUserSummary user);

/// Bottom sheet for adding ONE person to a group conversation: search by
/// username or email, pick a result, confirm.
///
/// * The user id sent to the server is always the `id` of a search result —
///   never typed, built or guessed.
/// * Searches are debounced, and a response is applied only if it belongs to
///   the latest query, so a slow old request can't overwrite newer results.
/// * The current user is hidden; existing members are listed but can't be
///   chosen.
/// * Closes with the added [ChatUserSummary] on success, or null if the
///   sheet was dismissed without adding anyone.
class AddConversationMemberSheet extends StatefulWidget {
  const AddConversationMemberSheet({
    super.key,
    required this.search,
    required this.onAdd,
    required this.existingMemberIds,
    this.currentUserId,
    this.debounce = const Duration(milliseconds: 350),
    this.loadUserPhoto,
  });

  final UserSearch search;
  final AddConversationMember onAdd;

  /// Ids of people already in the conversation.
  final Set<String> existingMemberIds;

  /// The signed-in user (never offered as a result).
  final String? currentUserId;

  final Duration debounce;

  /// Profile photo bytes for a user id; defaults to the shared
  /// [UserAvatarCache].
  final Future<Uint8List?> Function(String userId)? loadUserPhoto;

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

  /// Photos of users shown as results, loaded once per user.
  final Map<String, Uint8List> _photos = {};
  final Set<String> _photoRequested = {};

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

  Future<void> _select(ChatUserSummary user) async {
    if (_adding || _isExisting(user) || _isSelf(user)) return;

    final confirmed = await showNexusConfirmDialog(
      context,
      title: context.l10n.addMember2,
      message: 'Add ${_label(user)}'
          '${user.username.isNotEmpty && user.displayName.isNotEmpty ? ' (${user.username})' : ''}'
          ' to this group?',
      confirmLabel: context.l10n.add,
      icon: Icons.person_add_alt_1_rounded,
    );

    if (confirmed != true || !mounted || _adding) return;

    setState(() {
      _adding = true;
      _addError = null;
    });

    try {
      await widget.onAdd(user);
      if (!mounted) return;
      Navigator.pop(context, user);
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
                  title: context.l10n.addMember,
                  onClose: _adding ? null : () => Navigator.maybePop(context),
                ),
                const SizedBox(height: 14),
                _buildSearchField(p),
                const SizedBox(height: 6),
                if (_phase == _Phase.loading)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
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
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.focusBorder, width: 2),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: p.accent),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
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
            ),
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
        return _message(
          p,
          'Type at least ${AddConversationMemberSheet.minQueryLength} '
          'characters of a username or email.',
        );
      case _Phase.loading:
        return _results.isEmpty
            ? _message(p, context.l10n.searching)
            : _buildList(p, dimmed: true);
      case _Phase.empty:
        return _message(
          p,
          'No users found for "$_lastQuery".\n'
          'They may not have an account yet, or may hide themselves from search.',
        );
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

  Widget _buildList(NexusPalette p, {bool dimmed = false}) {
    return Opacity(
      opacity: dimmed ? 0.5 : 1,
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
        itemCount: _results.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final user = _results[index];
          final existing = _isExisting(user);
          final label = _label(user);
          final enabled = !existing && !_adding;
          final photo = _photos[user.id];

          return Opacity(
            key: ValueKey('add-member-${user.id}'),
            opacity: existing ? .6 : 1,
            child: NexusPickRow(
              selected: false,
              title: label,
              caption: existing
                  ? context.l10n.alreadyAMember
                  : (user.username.isNotEmpty && user.displayName.isNotEmpty
                      ? user.username
                      : null),
              leading: NexusPersonAvatar(
                initials: label.replaceAll('@', '').trim().isEmpty
                    ? '?'
                    : nexusInitials(label.replaceAll('@', '')),
                tone: nexusToneFor(user.id),
                image: photo == null
                    ? null
                    : Image.memory(photo, fit: BoxFit.cover),
              ),
              onTap: enabled ? () => _select(user) : null,
            ),
          );
        },
      ),
    );
  }
}
