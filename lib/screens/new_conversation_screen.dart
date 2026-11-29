import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/chat_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';

class NewConversationScreen extends StatefulWidget {
  const NewConversationScreen({
    super.key,
    this.searchUsers,
    this.loadUserPhoto,
    this.initialType,
  });

  /// Chosen before opening (Chats' "New Conversation" sheet): the page
  /// starts as that type and hides the Direct / Group switch. Null shows
  /// the switch, starting on Direct.
  final ChatType? initialType;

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
  final TextEditingController _memberSearchController =
      TextEditingController();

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

  @override
  void initState() {
    super.initState();
    _loadCurrentUser();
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

  List<_ConversationUser> get _filteredUsers {
    return _searchResults.where((user) => !_isMemberSelected(user)).toList();
  }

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

      if (_conversationType == ChatType.direct && _selectedMembers.length > 1) {
        _selectedMembers = [_selectedMembers.first];
      }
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
            displayName: user.displayName.isEmpty ? user.username : user.displayName,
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
      _selectedMembers = _selectedMembers
          .map((item) => item.id == userId ? item.copyWith(photo: bytes) : item)
          .toList();
    });
  }

  void _selectMember(_ConversationUser user) {
    // The box is cleared: a search still in flight must not refill the list.
    _searchDebounce?.cancel();
    _searchSeq++;
    setState(() {
      _memberValidationMessage = null;

      if (_conversationType == ChatType.direct) {
        _selectedMembers = [user];
      } else if (!_isMemberSelected(user)) {
        _selectedMembers = [..._selectedMembers, user];
      }

      _memberSearchController.clear();
      _memberSearchText = '';
      _searchResults = [];
    });
  }

  void _removeMember(_ConversationUser user) {
    setState(() {
      _selectedMembers =
          _selectedMembers.where((member) => member.id != user.id).toList();
      _memberValidationMessage = null;
    });
  }

  bool _validateMembers() {
    if (_conversationType == ChatType.direct && _selectedMembers.length != 1) {
      setState(() {
        _memberValidationMessage =
            'Select exactly one member for a direct conversation.';
      });
      return false;
    }

    if (_conversationType == ChatType.group && _selectedMembers.length < 2) {
      setState(() {
        _memberValidationMessage =
            'Select at least two members for a group conversation.';
      });
      return false;
    }

    setState(() {
      _memberValidationMessage = null;
    });
    return true;
  }

  String _directTitle() {
    if (_selectedMembers.isEmpty) return '';

    final person = _selectedMembers.first;
    final name = person.displayName.trim();
    if (name.isNotEmpty) return name;

    final username = person.username.trim();
    if (username.isNotEmpty) return username;

    return person.id;
  }

  Future<void> _createConversation() async {
    final isDirect = _conversationType == ChatType.direct;
    final formIsValid =
        isDirect ? true : (_formKey.currentState?.validate() ?? false);
    final membersAreValid = _validateMembers();

    if (!formIsValid || !membersAreValid) {
      return;
    }

    final title = isDirect ? _directTitle() : _titleController.text.trim();
    final description =
        isDirect ? '' : _descriptionController.text.trim();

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
            e is ChatServiceException
                ? e.message
                : context.l10n.couldNotCreateTheConversation,
          ),
          backgroundColor: kChatAccentColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            final isGroup = _conversationType == ChatType.group;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                  child: RiseIn(
                    offsetY: 8,
                    child: Row(
                      children: [
                        NexusBackButton(
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            switch (widget.initialType) {
                              ChatType.group => context.l10n.newGroupChat,
                              ChatType.direct => context.l10n.newDirectChat,
                              null => context.l10n.newConversation2,
                            },
                            style: NexusText.title(p),
                          ),
                        ),
                        NexusButton(
                          label: context.l10n.create,
                          trailingIcon: Icons.check_rounded,
                          compact: true,
                          loading: _isCreating,
                          onPressed: _canCreate ? _createConversation : null,
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.initialType == null)
                          RiseIn(
                            delay: const Duration(milliseconds: 60),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                NexusOverLabel(context.l10n.conversationType),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _TypeCard(
                                        icon: Icons.person_outline_rounded,
                                        label: context.l10n.direct,
                                        selected: !isGroup,
                                        onTap: () => _setConversationType(
                                          ChatType.direct,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: _TypeCard(
                                        icon: Icons.groups_outlined,
                                        label: context.l10n.group,
                                        selected: isGroup,
                                        onTap: () => _setConversationType(
                                          ChatType.group,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                            child: isGroup
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 18),
                                    child: _GroupInfoFields(
                                      titleController: _titleController,
                                      descriptionController:
                                          _descriptionController,
                                    ),
                                  )
                                : const SizedBox(width: double.infinity),
                          ),
                          const SizedBox(height: 18),
                          RiseIn(
                            delay: const Duration(milliseconds: 120),
                            child: _MembersSection(
                              conversationType: _conversationType,
                              selectedMembers: _selectedMembers,
                              filteredUsers: _visibleUsers,
                              hiddenCount: _filteredUsers.length -
                                  _visibleUsers.length,
                              onShowMore: _showMoreResults,
                              searchController: _memberSearchController,
                              validationMessage: _memberValidationMessage,
                              isSearching: _isSearching,
                              searchText: _memberSearchText,
                              onSearchChanged: _onMemberSearchChanged,
                              onSelectMember: _selectMember,
                              onRemoveMember: _removeMember,
                            ),
                          ),
                        ],
                      ),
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

/// Big glass choice card (Direct / Group).
class _TypeCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TypeCard({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final fg = selected ? Colors.white : p.ink;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: PressScale(
        pressedScale: .96,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            height: 96,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: selected
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [p.primaryTop, p.primary, p.primaryBottom],
                      stops: const [0, .6, 1],
                    )
                  : null,
              color: selected
                  ? null
                  : (p.isDark
                      ? Colors.white.withValues(alpha: .07)
                      : Colors.white.withValues(alpha: .6)),
              border: Border.all(
                color: selected
                    ? Colors.white.withValues(alpha: .25)
                    : (p.isDark
                        ? Colors.white.withValues(alpha: .12)
                        : Colors.white.withValues(alpha: .85)),
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: p.primary.withValues(alpha: .3),
                        blurRadius: 22,
                        offset: const Offset(0, 10),
                      ),
                    ]
                  : const [],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: fg, size: 26),
                const SizedBox(height: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: fg,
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

class _GroupInfoFields extends StatelessWidget {
  final TextEditingController titleController;
  final TextEditingController descriptionController;

  const _GroupInfoFields({
    required this.titleController,
    required this.descriptionController,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    InputBorder border(Color c, double w) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: c, width: w),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NexusOverLabel(context.l10n.title),
        const SizedBox(height: 8),
        TextFormField(
          controller: titleController,
          textInputAction: TextInputAction.next,
          cursorColor: p.focusBorder,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: p.ink,
          ),
          decoration: InputDecoration(
            hintText: context.l10n.eGSeniorSeminarCohortB,
            hintStyle: TextStyle(fontSize: 15, color: p.ink3),
            filled: true,
            fillColor: p.inputFill,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
            enabledBorder: border(p.inputBorder, 1),
            focusedBorder: border(p.focusBorder, 2),
            errorBorder: border(p.danger, 2),
            focusedErrorBorder: border(p.danger, 2),
            errorStyle: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.danger,
            ),
          ),
          validator: (value) {
            if ((value ?? '').trim().isEmpty) {
              return context.l10n.titleIsRequired;
            }
            return null;
          },
        ),
        const SizedBox(height: 16),
        NexusOverLabel(context.l10n.description),
        const SizedBox(height: 8),
        NexusArea(
          controller: descriptionController,
          hintText:
              context.l10n.summaryOfObjectivesTopicFocusOr,
          minLines: 3,
          maxLines: 5,
        ),
      ],
    );
  }
}

class _MembersSection extends StatelessWidget {
  final ChatType conversationType;
  final List<_ConversationUser> selectedMembers;
  final List<_ConversationUser> filteredUsers;

  /// Ranked matches not yet shown; revealed by [onShowMore].
  final int hiddenCount;
  final VoidCallback onShowMore;
  final TextEditingController searchController;
  final String? validationMessage;
  final bool isSearching;
  final String searchText;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<_ConversationUser> onSelectMember;
  final ValueChanged<_ConversationUser> onRemoveMember;

  const _MembersSection({
    required this.conversationType,
    required this.selectedMembers,
    required this.filteredUsers,
    required this.hiddenCount,
    required this.onShowMore,
    required this.searchController,
    required this.validationMessage,
    required this.isSearching,
    required this.searchText,
    required this.onSearchChanged,
    required this.onSelectMember,
    required this.onRemoveMember,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final hint = conversationType == ChatType.direct
        ? context.l10n.selectOneUser
        : context.l10n.selectAtLeastTwoUsers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: NexusOverLabel(context.l10n.members)),
            Text(hint, style: NexusText.cap(p)),
          ],
        ),
        const SizedBox(height: 10),
        if (selectedMembers.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final member in selectedMembers)
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => onRemoveMember(member),
                  child: NexusToneChip(
                    label: '${member.displayName}  ✕',
                    tone: NexusTone.solid,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        NexusInput(
          controller: searchController,
          hintText: context.l10n.searchUsersByNameOrUsername,
          icon: Icons.search_rounded,
          onChanged: onSearchChanged,
          suffix: isSearching
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: p.primary,
                  ),
                )
              : null,
        ),
        if (validationMessage != null) ...[
          const SizedBox(height: 8),
          Text(
            validationMessage!,
            style: TextStyle(
              color: p.danger,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 14),
        NexusOverLabel(context.l10n.suggestedUsers),
        const SizedBox(height: 8),
        if (filteredUsers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              searchText.trim().isEmpty
                  ? context.l10n.searchForAUserToAdd
                  : searchText.trim().length <
                          NewConversationScreen.minQueryLength
                      ? context.l10n.typeAtLeastChars(NewConversationScreen.minQueryLength)
                      : isSearching
                          ? context.l10n.searching
                          : context.l10n.noUsersFound,
              textAlign: TextAlign.center,
              style: NexusText.small(p),
            ),
          )
        else ...[
          for (var i = 0; i < filteredUsers.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            RiseIn(
              key: ValueKey('user-${filteredUsers[i].id}'),
              // Revealed rows animate from their own position, not the top.
              delay: Duration(
                milliseconds: 30 * (i % NewConversationScreen.resultPageSize),
              ),
              offsetY: 8,
              child: _UserSearchResultTile(
                user: filteredUsers[i],
                onTap: () => onSelectMember(filteredUsers[i]),
              ),
            ),
          ],
          if (hiddenCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton(
                key: const ValueKey('show-more-users'),
                onPressed: onShowMore,
                style: TextButton.styleFrom(foregroundColor: p.primary),
                child: Text(
                  'Show more ($hiddenCount)',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _UserSearchResultTile extends StatelessWidget {
  final _ConversationUser user;
  final VoidCallback onTap;

  const _UserSearchResultTile({
    required this.user,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return PressScale(
      pressedScale: .97,
      child: GlassSurface(
        radius: 18,
        padding: EdgeInsets.zero,
        blurSigma: 12,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  _UserAvatar(user: user, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.strong(p),
                        ),
                        Text(
                          user.roleHint.isEmpty
                              ? user.username
                              : '${user.username} • ${user.roleHint}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.cap(p),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: p.ink3, width: 2),
                    ),
                    child: Icon(Icons.add_rounded, size: 16, color: p.ink3),
                  ),
                ],
              ),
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

  const _UserAvatar({
    required this.user,
    required this.size,
  });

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
