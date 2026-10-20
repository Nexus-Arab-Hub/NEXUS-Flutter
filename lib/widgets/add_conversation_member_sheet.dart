import 'dart:async';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';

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
  });

  final UserSearch search;
  final AddConversationMember onAdd;

  /// Ids of people already in the conversation.
  final Set<String> existingMemberIds;

  /// The signed-in user (never offered as a result).
  final String? currentUserId;

  final Duration debounce;

  /// Shortest query that is sent to the server.
  static const int minQueryLength = 2;

  @override
  State<AddConversationMemberSheet> createState() =>
      _AddConversationMemberSheetState();
}

enum _Phase { idle, loading, results, empty, error }

class _AddConversationMemberSheetState
    extends State<AddConversationMemberSheet> {
  static const Color _mutedText = Color(0xFF5D656B);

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
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = const [];
        _phase = _Phase.error;
        _searchError = _messageOf(e);
      });
    }
  }

  static String _messageOf(Object error) {
    final text = error.toString().trim();
    return text.isEmpty || text.startsWith('Instance of')
        ? 'Could not search users.'
        : text;
  }

  String _label(ChatUserSummary user) =>
      user.displayName.trim().isNotEmpty ? user.displayName : user.username;

  Future<void> _select(ChatUserSummary user) async {
    if (_adding || _isExisting(user) || _isSelf(user)) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFFAF9FC),
        title: const Text('Add member?'),
        content: Text(
          'Add ${_label(user)}'
          '${user.username.isNotEmpty && user.displayName.isNotEmpty ? ' (${user.username})' : ''}'
          ' to this group?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel', style: TextStyle(color: _mutedText)),
          ),
          TextButton(
            key: const ValueKey('confirm-add-member'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Add',
              style: TextStyle(
                color: kChatAccentColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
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
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return PopScope(
      // Don't dismiss mid-request: the result of the add must be reported.
      canPop: !_adding,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.8,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFFFAF9FC),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          // ListTile paints on the nearest Material; one must sit below the
          // decorated Container above.
          child: Material(
            type: MaterialType.transparency,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD4D6DA),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 10),
                    child: Text(
                      'Add member',
                      style: TextStyle(
                        color: Color(0xFF171A1C),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  _buildSearchField(),
                  if (_phase == _Phase.loading)
                    const LinearProgressIndicator(
                      minHeight: 2,
                      color: kChatAccentColor,
                      backgroundColor: Color(0xFFE5E7EB),
                    )
                  else
                    const SizedBox(height: 2),
                  if (_addError != null) _buildBanner(_addError!),
                  Flexible(child: _buildBody()),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchField() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFEFEFF1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.search_rounded, size: 20, color: _mutedText),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('add-member-search'),
                controller: _controller,
                enabled: !_adding,
                autofocus: true,
                cursorColor: kChatAccentColor,
                textInputAction: TextInputAction.search,
                style: const TextStyle(fontSize: 14),
                decoration: const InputDecoration(
                  hintText: 'Search by username or email',
                  hintStyle: TextStyle(color: Color(0xFF8C9297), fontSize: 14),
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
                child: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: _mutedText,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBanner(String message) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        key: const ValueKey('add-member-error'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFFBE9EA),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: kChatAccentColor,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF171A1C),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (_phase) {
      case _Phase.idle:
        return _message(
          'Type at least ${AddConversationMemberSheet.minQueryLength} '
          'characters of a username or email.',
        );
      case _Phase.loading:
        return _results.isEmpty
            ? _message('Searching…')
            : _buildList(dimmed: true);
      case _Phase.empty:
        return _message(
          'No users found for "$_lastQuery".\n'
          'They may not have an account yet, or may hide themselves from search.',
        );
      case _Phase.error:
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _searchError ?? 'Could not search users.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: _mutedText),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                key: const ValueKey('add-member-retry'),
                onPressed: () => _runSearch(_lastQuery),
                child: const Text('Retry'),
              ),
            ],
          ),
        );
      case _Phase.results:
        return _buildList();
    }
  }

  Widget _message(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 13, color: _mutedText, height: 1.4),
    ),
  );

  Widget _buildList({bool dimmed = false}) {
    return Opacity(
      opacity: dimmed ? 0.5 : 1,
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        itemCount: _results.length,
        itemBuilder: (context, index) {
          final user = _results[index];
          final existing = _isExisting(user);
          final label = _label(user);

          return ListTile(
            key: ValueKey('add-member-${user.id}'),
            enabled: !existing && !_adding,
            leading: CircleAvatar(
              backgroundColor: const Color(0xFFD8E4EB),
              child: Text(
                label.replaceAll('@', '').trim().isEmpty
                    ? '?'
                    : label.replaceAll('@', '').trim()[0].toUpperCase(),
                style: const TextStyle(
                  color: Color(0xFF263238),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            title: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: user.username.isNotEmpty && user.displayName.isNotEmpty
                ? Text(user.username)
                : null,
            trailing: existing
                ? const Text(
                    'Already a member',
                    style: TextStyle(fontSize: 12, color: _mutedText),
                  )
                : (_adding
                      ? null
                      : const Icon(Icons.person_add_alt_1_outlined, size: 20)),
            onTap: existing || _adding ? null : () => _select(user),
          );
        },
      ),
    );
  }
}
