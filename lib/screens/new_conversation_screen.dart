import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../utils/user_messages.dart';
import '../models/chat_models.dart';
import '../services/chat_service.dart';
import '../services/people_directory.dart';
import '../services/user_search_ranking.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../utils/text_direction.dart';

/// What "New chat" returns when a person is tapped: the caller opens the
/// direct chat with them (an existing one is reused, see `openDirectChat`).
class NewChatPick {
  const NewChatPick({
    required this.userId,
    required this.name,
    this.username = '',
  });

  final String userId;
  final String name;
  final String username;
}

/// "New chat": the people you share workspaces with are listed at once;
/// tapping one returns a [NewChatPick] (the caller opens that chat), and a
/// "New group" row turns the same list into a multi-select that creates a
/// group and returns its [ChatConversation].
class NewConversationScreen extends StatefulWidget {
  const NewConversationScreen({
    super.key,
    this.searchUsers,
    this.loadUserPhoto,
    this.loadSuggestions,
    this.loadRecents,
    this.initialType,
  });

  /// Null (from "New chat"): people list with a "New group" row. Group:
  /// opens straight in group mode. Direct: people list without the row.
  final ChatType? initialType;

  /// People suggested before anything is typed; defaults to
  /// [PeopleDirectory.people] (classmates from your workspaces).
  final Future<List<ChatUserSummary>> Function()? loadSuggestions;

  /// Conversations stored on this phone, for the "Recent chats" people;
  /// defaults to [ChatService.getCachedConversations].
  final Future<List<ChatConversation>> Function()? loadRecents;

  /// User search; defaults to [ChatService.searchUsers] (ranked results).
  final Future<List<ChatUserSummary>> Function(String query)? searchUsers;

  /// Profile photo bytes for a user id; defaults to
  /// [ChatService.fetchUserAvatarBytes].
  final Future<Uint8List?> Function(String userId)? loadUserPhoto;

  /// Shorter queries send no request: one letter matches almost everyone.
  static const int minQueryLength = 2;

  /// Results shown at first and added per "Show more" tap.
  static const int resultPageSize = 10;

  @override
  State<NewConversationScreen> createState() => _NewConversationScreenState();
}

class _NewConversationScreenState extends State<NewConversationScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final ChatService _service = ChatService.shared;

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _memberSearchController = TextEditingController();

  late ChatType _conversationType = widget.initialType ?? ChatType.direct;

  List<_ConversationUser> _selectedMembers = [];
  List<_ConversationUser> _searchResults = [];
  String _memberSearchText = '';
  String? _memberValidationMessage;
  bool _isCreating = false;
  bool _isSearching = false;
  String? _currentUserId;
  Timer? _searchDebounce;

  /// Bumped by every edit, search and selection; a response whose number is
  /// no longer current is stale and ignored.
  int _searchSeq = 0;
  int _visibleCount = NewConversationScreen.resultPageSize;
  final Set<String> _photoRequested = {};
  final Map<String, Uint8List> _photoCache = {};

  List<_ConversationUser> _suggestions = const [];
  bool _suggestionsLoaded = false;

  /// People you already chat with, newest first: on this phone, so they
  /// show at once while the classmates load.
  List<_ConversationUser> _recents = const [];
  static const int _recentLimit = 6;
  bool _showDescription = false;

  @override
  void initState() {
    super.initState();
    _loadCurrentUser();
    _loadRecents();
    _loadSuggestions();
    // A group needs a name: Create enables as it is typed.
    _titleController.addListener(_onTitleChanged);
  }

  void _onTitleChanged() {
    if (mounted && _conversationType == ChatType.group) setState(() {});
  }

  /// Create is enabled only for a selection the server will accept: one
  /// person for a direct chat, two or more and a name for a group. It used
  /// to look enabled with nobody selected and only complain after a tap.
  bool get _canCreate {
    if (_isCreating) return false;
    if (_conversationType == ChatType.direct) {
      return _selectedMembers.length == 1;
    }
    return _selectedMembers.length >= 2 &&
        _titleController.text.trim().isNotEmpty;
  }

  Future<void> _loadRecents() async {
    final load = widget.loadRecents ?? _service.getCachedConversations;
    final List<ChatConversation> chats;
    final String? me;
    try {
      chats = [...await load()]
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      me = await _service.getCurrentUserId();
    } catch (_) {
      return; // Only a shortcut: the search is still there.
    }
    if (!mounted) return;
    final people = <String, _ConversationUser>{};
    for (final chat in chats) {
      if (chat.type != ChatType.direct) continue;
      final peer = chat.members.where((m) => m.userId != me).firstOrNull;
      if (peer == null || peer.userId.isEmpty) continue;
      final name = peer.displayName.trim();
      people.putIfAbsent(
        peer.userId,
        () => _ConversationUser(
          id: peer.userId,
          username: peer.username,
          displayName: name.isEmpty ? chat.name : name,
          roleHint: '',
        ),
      );
    }
    setState(() => _recents = people.values.toList());
    _loadSearchPhotos(_recents.take(_recentLimit).toList());
  }

  Future<void> _loadSuggestions() async {
    List<ChatUserSummary> people;
    try {
      final load = widget.loadSuggestions ?? PeopleDirectory.instance.people;
      people = await load();
    } catch (_) {
      people = const [];
    }
    if (!mounted) return;
    setState(() {
      _suggestions = [
        for (final u in people)
          if (u.id.isNotEmpty && u.id != _currentUserId)
            _ConversationUser(
              id: u.id,
              username: u.username,
              displayName: u.displayName.isEmpty ? u.username : u.displayName,
              roleHint: u.roleHint,
            ),
      ];
      _suggestionsLoaded = true;
    });
    // Faces for the first screenful; the rest keep their initials.
    _loadSearchPhotos(_suggestions.take(20).toList());
  }

  /// Instant local narrowing of the suggestions (any length of query).
  List<_ConversationUser> _filterLocal(
    List<_ConversationUser> people,
    String query,
  ) {
    final mine = _currentUserId;
    return matchPeople(
      query,
      people.where((p) => p.id != mine),
      of: (p) =>
          (name: p.displayName, username: p.username, workspace: p.roleHint),
    );
  }

  /// Direct: the person is the answer, the chat opens. Group: toggles the
  /// round check. The search stays as it is, so several people can be
  /// ticked from the same results before creating the group.
  void _onPersonTap(_ConversationUser user, {required bool fromSearch}) {
    if (_conversationType == ChatType.direct) {
      Navigator.pop(
        context,
        NewChatPick(
          userId: user.id,
          name: _nameOf(user),
          username: user.username,
        ),
      );
      return;
    }
    if (_isMemberSelected(user)) {
      _removeMember(user);
    } else {
      _selectMember(
        _photoCache.containsKey(user.id)
            ? user.copyWith(photo: _photoCache[user.id])
            : user,
        clearSearch: false,
      );
    }
  }

  /// Group: ticks every person in [users] (or unticks them all when they
  /// are all ticked already), so a whole class is added in one tap.
  void _toggleAll(List<_ConversationUser> users) {
    if (users.isEmpty) return;
    final allPicked = users.every(_isMemberSelected);
    setState(() {
      _memberValidationMessage = null;
      if (allPicked) {
        final ids = {for (final u in users) u.id};
        _selectedMembers =
            _selectedMembers.where((m) => !ids.contains(m.id)).toList();
      } else {
        _selectedMembers = [
          ..._selectedMembers,
          for (final u in users)
            if (!_isMemberSelected(u))
              _photoCache.containsKey(u.id)
                  ? u.copyWith(photo: _photoCache[u.id])
                  : u,
        ];
      }
    });
  }

  String? _toggleAllLabel(List<_ConversationUser> users) {
    if (users.length < 2) return null;
    return users.every(_isMemberSelected)
        ? context.l10n.deselectAll
        : context.l10n.selectAllCount(users.length);
  }

  static String _nameOf(_ConversationUser person) {
    final name = person.displayName.trim();
    if (name.isNotEmpty) return name;
    final username = person.username.trim();
    return username.isNotEmpty ? username : person.id;
  }

  Future<void> _loadCurrentUser() async {
    final id = await _service.getCurrentUserId();
    if (!mounted) return;
    setState(() => _currentUserId = id);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _titleController.removeListener(_onTitleChanged);
    _titleController.dispose();
    _descriptionController.dispose();
    _memberSearchController.dispose();
    super.dispose();
  }

  /// Server results; picked people stay in place with a filled check.
  List<_ConversationUser> get _filteredUsers => _searchResults;

  List<_ConversationUser> get _visibleUsers =>
      _filteredUsers.take(_visibleCount).toList();

  void _showMoreResults() {
    setState(() => _visibleCount += NewConversationScreen.resultPageSize);
    _loadSearchPhotos(_visibleUsers);
  }

  bool _isMemberSelected(_ConversationUser user) {
    return _selectedMembers.any((member) => member.id == user.id);
  }

  void _setConversationType(ChatType type) {
    setState(() {
      _conversationType = type;
      _memberValidationMessage = null;

      // Back from group to the people list: the half-built group is
      // dropped (direct needs no selection, a tap opens the chat).
      if (_conversationType == ChatType.direct) _selectedMembers = [];
    });
  }

  void _onMemberSearchChanged(String value) {
    _searchDebounce?.cancel();
    // Any edit invalidates a search that is still in flight.
    _searchSeq++;

    setState(() {
      _memberSearchText = value;
      _memberValidationMessage = null;
    });

    final query = value.trim();
    if (query.length < NewConversationScreen.minQueryLength) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _searchUsers(query);
    });
  }

  Future<void> _searchUsers(String query) async {
    final seq = ++_searchSeq;
    setState(() => _isSearching = true);

    try {
      final search = widget.searchUsers ?? _service.searchUsers;
      final users = await search(query);
      if (!mounted || seq != _searchSeq) return; // stale response

      final mapped = <_ConversationUser>[];
      final seen = <String>{};
      for (final user in users) {
        if (user.id.isEmpty || !seen.add(user.id)) continue;
        if (_currentUserId != null && user.id == _currentUserId) continue;
        mapped.add(
          _ConversationUser(
            id: user.id,
            username: user.username,
            displayName: user.displayName.isEmpty
                ? user.username
                : user.displayName,
            roleHint: user.roleHint,
          ),
        );
      }

      setState(() {
        _searchResults = [
          for (final user in mapped)
            _photoCache.containsKey(user.id)
                ? user.copyWith(photo: _photoCache[user.id])
                : user,
        ];
        _isSearching = false;
        _visibleCount = NewConversationScreen.resultPageSize;
      });

      _loadSearchPhotos(_visibleUsers);
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
    }
  }

  /// Fetches photos only for rows on screen, once per user, all at once
  /// (the shared cache serves known photos without the network).
  Future<void> _loadSearchPhotos(List<_ConversationUser> users) async {
    final loadPhoto = widget.loadUserPhoto ?? _service.fetchUserAvatarBytes;
    await Future.wait([
      for (final user in users)
        if (_photoRequested.add(user.id)) _loadSearchPhoto(user.id, loadPhoto),
    ]);
  }

  Future<void> _loadSearchPhoto(
    String userId,
    Future<Uint8List?> Function(String userId) loadPhoto,
  ) async {
    final bytes = await loadPhoto(userId);
    if (!mounted || bytes == null || bytes.isEmpty) return;

    _photoCache[userId] = bytes;
    setState(() {
      _searchResults = _searchResults
          .map((item) => item.id == userId ? item.copyWith(photo: bytes) : item)
          .toList();
      _suggestions = _suggestions
          .map((item) => item.id == userId ? item.copyWith(photo: bytes) : item)
          .toList();
      _recents = _recents
          .map((item) => item.id == userId ? item.copyWith(photo: bytes) : item)
          .toList();
      _selectedMembers = _selectedMembers
          .map((item) => item.id == userId ? item.copyWith(photo: bytes) : item)
          .toList();
    });
  }

  void _selectMember(_ConversationUser user, {bool clearSearch = true}) {
    if (clearSearch) {
      // The box is cleared: a search still in flight must not refill it.
      _searchDebounce?.cancel();
      _searchSeq++;
    }
    setState(() {
      _memberValidationMessage = null;

      if (_conversationType == ChatType.direct) {
        _selectedMembers = [user];
      } else if (!_isMemberSelected(user)) {
        _selectedMembers = [..._selectedMembers, user];
      }

      if (clearSearch) {
        _memberSearchController.clear();
        _memberSearchText = '';
        _searchResults = [];
        _isSearching = false;
      }
    });
  }

  void _removeMember(_ConversationUser user) {
    setState(() {
      _selectedMembers = _selectedMembers
          .where((member) => member.id != user.id)
          .toList();
      _memberValidationMessage = null;
    });
  }

  bool _validateMembers() {
    if (_conversationType == ChatType.direct && _selectedMembers.length != 1) {
      setState(() {
        _memberValidationMessage = context.l10n.selectExactlyOneMember;
      });
      return false;
    }

    if (_conversationType == ChatType.group && _selectedMembers.length < 2) {
      setState(() {
        _memberValidationMessage = context.l10n.selectAtLeastTwoMembers;
      });
      return false;
    }

    setState(() {
      _memberValidationMessage = null;
    });
    return true;
  }

  String _directTitle() =>
      _selectedMembers.isEmpty ? '' : _nameOf(_selectedMembers.first);

  Future<void> _createConversation() async {
    final isDirect = _conversationType == ChatType.direct;
    final formIsValid = isDirect
        ? true
        : (_formKey.currentState?.validate() ?? false);
    final membersAreValid = _validateMembers();

    if (!formIsValid || !membersAreValid) {
      return;
    }

    final title = isDirect ? _directTitle() : _titleController.text.trim();
    final description = isDirect ? '' : _descriptionController.text.trim();

    setState(() => _isCreating = true);

    try {
      // Reuse an existing one-to-one chat with this person instead of
      // creating a duplicate thread.
      if (isDirect && _selectedMembers.length == 1) {
        final existing = ChatService.findDirectConversationWith(
          await _service.getCachedConversations(),
          _selectedMembers.single.id,
        );
        if (existing != null) {
          if (!mounted) return;
          setState(() => _isCreating = false);
          Navigator.pop(context, existing);
          return;
        }
      }

      final id = await _service.createConversation(
        type: _conversationType,
        title: title,
        description: description,
        memberIds: _selectedMembers.map((member) => member.id).toList(),
      );

      ChatConversation conversation;
      try {
        conversation = await _service.getConversationFromServer(id);
      } catch (_) {
        conversation = ChatConversation(
          id: id,
          name: title,
          description: description,
          avatarUrl: '',
          lastMessage: '',
          timestamp: DateTime.now(),
          unreadCount: 0,
          isOnline: false,
          type: _conversationType,
          members: _selectedMembers
              .map(
                (member) => ChatMember(
                  userId: member.id,
                  username: member.username,
                  displayName: member.displayName,
                  avatarUrl: '',
                  role: ConversationRole.member,
                ),
              )
              .toList(),
        );
      }

      if (!mounted) return;

      setState(() => _isCreating = false);
      Navigator.pop(context, conversation);
    } catch (e) {
      if (!mounted) return;

      setState(() => _isCreating = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userMessageFor(e, fallback: context.l10n.couldNotCreateTheConversation),
          ),
          backgroundColor: kChatAccentColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isGroup = _conversationType == ChatType.group;
    // Group mode opened from "New chat": Back returns to the people list.
    final groupFromChat = isGroup && widget.initialType == null;
    return PopScope(
      canPop: !groupFromChat,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && groupFromChat) _setConversationType(ChatType.direct);
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: NexusBackdrop(
          child: SafeArea(
            child: Builder(
              builder: (context) {
                final p = NexusScope.of(context);
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Row(
                        children: [
                          NexusBackButton(
                            onPressed: () => Navigator.maybePop(context),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(switch (widget.initialType) {
                                ChatType.group => context.l10n.newGroupChat,
                                ChatType.direct => context.l10n.newDirectChat,
                                null =>
                                  isGroup
                                      ? context.l10n.newGroupChat
                                      : context.l10n.newChatFab,
                              }, style: NexusText.title(p)),
                            ),
                          ),
                          if (isGroup && _selectedMembers.isNotEmpty)
                            Text(
                              context.l10n.selectedCount(
                                _selectedMembers.length,
                              ),
                              style: NexusText.small(p),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640),
                          child: _buildList(p, isGroup),
                        ),
                      ),
                    ),
                    if (isGroup) _buildCreateBar(p),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildList(NexusPalette p, bool isGroup) {
    final l10n = context.l10n;
    final query = _memberSearchText.trim();
    final searching = query.length >= NewConversationScreen.minQueryLength;
    // Before typing, the last few; a search looks through all of them.
    final matchingRecents = _filterLocal(_recents, query);
    final recents = query.isEmpty
        ? matchingRecents.take(_recentLimit).toList()
        : matchingRecents;
    final recentIds = {for (final user in recents) user.id};
    final local = _filterLocal(
      _suggestions,
      query,
    ).where((user) => !recentIds.contains(user.id)).toList();

    return Form(
      key: _formKey,
      // One scroll view, not a lazy list: the page has a few sections and
      // each people card is a single Column anyway.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isGroup) ...[
              _GroupNameField(controller: _titleController),
              if (_showDescription) ...[
                const SizedBox(height: 10),
                NexusArea(
                  controller: _descriptionController,
                  hintText: l10n.summaryOfObjectivesTopicFocusOr,
                  minLines: 2,
                  maxLines: 4,
                ),
              ] else
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const ValueKey('add-description'),
                    onPressed: () => setState(() => _showDescription = true),
                    style: TextButton.styleFrom(
                      foregroundColor: p.ink2,
                      minimumSize: const Size(48, 44),
                    ),
                    icon: const Icon(Icons.notes_rounded, size: 18),
                    label: Text(l10n.addDescription),
                  ),
                ),
              const SizedBox(height: 6),
              _SelectedStrip(
                members: _selectedMembers,
                onRemove: _removeMember,
              ),
              const SizedBox(height: 12),
            ],
            NexusInput(
              controller: _memberSearchController,
              hintText: l10n.searchUsersByNameOrUsername,
              icon: Icons.search_rounded,
              onChanged: _onMemberSearchChanged,
              suffix: _isSearching
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: p.accent,
                      ),
                    )
                  : null,
            ),
            if (_memberValidationMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _memberValidationMessage!,
                style: TextStyle(
                  color: p.danger,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 14),
            // From a plain "New chat": a group is one row away, not a
            // question asked before seeing anyone (H1).
            if (!isGroup && widget.initialType == null) ...[
              _NewGroupRow(onTap: () => _setConversationType(ChatType.group)),
              const SizedBox(height: 18),
            ],
            if (searching) ...[
              NexusSectionHeader(
                key: const ValueKey('search-results-header'),
                title: l10n.searchResultsTitle,
                actionLabel: isGroup ? _toggleAllLabel(_visibleUsers) : null,
                onAction: () => _toggleAll(_visibleUsers),
              ),
              const SizedBox(height: 8),
              if (_visibleUsers.isEmpty)
                _hint(p, _isSearching ? l10n.searching : l10n.noUsersFound)
              else
                _PeopleCard(
                  children: [
                    for (final user in _visibleUsers)
                      _PersonRow(
                        key: ValueKey('user-${user.id}'),
                        user: user,
                        group: isGroup,
                        selected: _isMemberSelected(user),
                        onTap: () => _onPersonTap(user, fromSearch: true),
                      ),
                  ],
                ),
              if (_filteredUsers.length - _visibleUsers.length > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextButton(
                    key: const ValueKey('show-more-users'),
                    onPressed: _showMoreResults,
                    style: TextButton.styleFrom(foregroundColor: p.primary),
                    child: Text(
                      l10n.showMoreCount(
                        _filteredUsers.length - _visibleUsers.length,
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              if (recents.isNotEmpty || local.isNotEmpty)
                const SizedBox(height: 18),
            ] else if (query.isNotEmpty)
              _hint(
                p,
                l10n.typeAtLeastChars(NewConversationScreen.minQueryLength),
              ),
            if (recents.isNotEmpty) ...[
              NexusSectionHeader(
                key: const ValueKey('recents-header'),
                title: l10n.forwardRecentChats,
              ),
              const SizedBox(height: 8),
              _PeopleCard(
                children: [
                  for (final user in recents)
                    _PersonRow(
                      key: ValueKey('recent-${user.id}'),
                      user: user,
                      group: isGroup,
                      selected: _isMemberSelected(user),
                      onTap: () => _onPersonTap(user, fromSearch: false),
                    ),
                ],
              ),
              const SizedBox(height: 18),
            ],
            // Classmates, before anything is typed (H2); typing narrows them.
            if (local.isNotEmpty) ...[
              NexusSectionHeader(
                key: const ValueKey('suggestions-header'),
                title: l10n.peopleFromWorkspaces,
                actionLabel: isGroup ? _toggleAllLabel(local) : null,
                onAction: () => _toggleAll(local),
              ),
              const SizedBox(height: 8),
              _PeopleCard(
                children: [
                  for (final user in local)
                    _PersonRow(
                      key: ValueKey('suggested-${user.id}'),
                      user: _photoCache.containsKey(user.id)
                          ? user.copyWith(photo: _photoCache[user.id])
                          : user,
                      group: isGroup,
                      selected: _isMemberSelected(user),
                      onTap: () => _onPersonTap(user, fromSearch: false),
                    ),
                ],
              ),
            ] else if (!_suggestionsLoaded)
              _hint(p, l10n.loading)
            else if (!searching && query.isEmpty && recents.isEmpty)
              _hint(p, l10n.noPeopleYet),
          ],
        ),
      ),
    );
  }

  Widget _hint(NexusPalette p, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(text, textAlign: TextAlign.center, style: NexusText.small(p)),
  );

  /// The one action of group mode, at the bottom (thumb reach), saying
  /// what it will do: "Create group · 3".
  Widget _buildCreateBar(NexusPalette p) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.glassTop,
        border: Border(top: BorderSide(color: p.glassBorder)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: NexusButton(
              key: const ValueKey('create-group'),
              label: _selectedMembers.length >= 2
                  ? context.l10n.createGroupCount(_selectedMembers.length)
                  : context.l10n.pickAtLeastTwo,
              leadingIcon: Icons.groups_rounded,
              loading: _isCreating,
              onPressed: _canCreate ? _createConversation : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Group name, one line, the first thing in group mode.
class _GroupNameField extends StatelessWidget {
  const _GroupNameField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    InputBorder border(Color c, double w) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(NexusRadius.md),
      borderSide: BorderSide(color: c, width: w),
    );
    return TypingDirection(
      controller: controller,
      builder: (_, typingDirection) => TextFormField(
        textDirection: typingDirection,
      key: const ValueKey('group-name'),
      controller: controller,
      textInputAction: TextInputAction.next,
      cursorColor: p.focusBorder,
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: p.ink),
      decoration: InputDecoration(
        labelText: context.l10n.groupNameLabel,
        hintText: context.l10n.eGSeniorSeminarCohortB,
        hintStyle: TextStyle(fontSize: 15, color: p.ink3),
        prefixIcon: Icon(Icons.groups_outlined, color: p.ink3),
        filled: true,
        fillColor: p.inputFill,
        enabledBorder: border(p.inputBorder, 1),
        focusedBorder: border(p.focusBorder, 1.5),
        errorBorder: border(p.danger, 1.5),
        focusedErrorBorder: border(p.danger, 1.5),
      ),
      validator: (value) =>
          (value ?? '').trim().isEmpty ? context.l10n.titleIsRequired : null,
    ));
  }
}

/// Faces of the people picked so far; tap a face to take it out.
class _SelectedStrip extends StatelessWidget {
  const _SelectedStrip({required this.members, required this.onRemove});

  final List<_ConversationUser> members;
  final ValueChanged<_ConversationUser> onRemove;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: AlignmentDirectional.topStart,
      child: members.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                context.l10n.pickAtLeastTwo,
                style: NexusText.small(p),
              ),
            )
          : SizedBox(
              key: const ValueKey('selected-strip'),
              height: 84,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: members.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  final m = members[i];
                  final first = m.displayName.trim().split(' ').first;
                  return Semantics(
                    button: true,
                    label: context.l10n.removeFromSelection(m.displayName),
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(NexusRadius.md),
                      onTap: () => onRemove(m),
                      child: SizedBox(
                        width: 60,
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                _UserAvatar(user: m, size: 52),
                                PositionedDirectional(
                                  end: -2,
                                  top: -2,
                                  child: Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      color: p.ink2,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: p.glassTop,
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.close_rounded,
                                      size: 12,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              first.isEmpty ? m.displayName : first,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.small(p).copyWith(
                                color: p.ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}

class _NewGroupRow extends StatelessWidget {
  const _NewGroupRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return GlassSurface(
      padding: EdgeInsets.zero,
      shadow: false,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey('new-group-row'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: p.primary,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.group_add_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.newGroupChat,
                        style: NexusText.strong(p),
                      ),
                      Text(
                        context.l10n.newGroupRowSubtitle,
                        style: NexusText.small(p),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: p.ink3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One white card holding a list of people, separated by hairlines.
class _PeopleCard extends StatelessWidget {
  const _PeopleCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return GlassSurface(
      padding: EdgeInsets.zero,
      shadow: false,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 70, color: p.glassBorder),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// A person: photo, name, username / shared workspaces, and either a round
/// check (group: picked or not) or a message icon (direct: opens the chat).
class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.user,
    required this.group,
    required this.selected,
    required this.onTap,
  });

  final _ConversationUser user;
  final bool group;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final sub = [
      user.username,
      user.roleHint,
    ].where((s) => s.trim().isNotEmpty).join(' · ');
    return Semantics(
      button: true,
      selected: group ? selected : null,
      child: Material(
        color: selected ? p.soft.withValues(alpha: .55) : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(
              children: [
                _UserAvatar(user: user, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ContentText(
                        user.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NexusText.strong(p),
                      ),
                      if (sub.isNotEmpty)
                        ContentText(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.small(p),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (group)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? p.primary : Colors.transparent,
                      border: Border.all(
                        color: selected ? p.primary : p.inputBorder,
                        width: 2,
                      ),
                    ),
                    child: selected
                        ? const Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: Colors.white,
                          )
                        : null,
                  )
                else
                  Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 20,
                    color: p.accent,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UserAvatar extends StatelessWidget {
  final _ConversationUser user;
  final double size;

  const _UserAvatar({required this.user, required this.size});

  @override
  Widget build(BuildContext context) {
    final photo = user.photo;
    return NexusPersonAvatar(
      initials: user.displayName.trim().isEmpty
          ? '?'
          : nexusInitials(user.displayName),
      tone: nexusToneFor(user.id),
      size: size,
      image: photo != null && photo.isNotEmpty
          ? Image.memory(photo, fit: BoxFit.cover)
          : null,
    );
  }
}

class _ConversationUser {
  final String id;
  final String username;
  final String displayName;
  final String roleHint;
  final Uint8List? photo;

  const _ConversationUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.roleHint,
    this.photo,
  });

  _ConversationUser copyWith({Uint8List? photo}) {
    return _ConversationUser(
      id: id,
      username: username,
      displayName: displayName,
      roleHint: roleHint,
      photo: photo ?? this.photo,
    );
  }
}
