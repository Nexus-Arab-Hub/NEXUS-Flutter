import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/chat_service.dart';

class NewConversationScreen extends StatefulWidget {
  const NewConversationScreen({super.key});

  @override
  State<NewConversationScreen> createState() => _NewConversationScreenState();
}

class _NewConversationScreenState extends State<NewConversationScreen> {
  static const Color _backgroundColor = Color(0xFFFAF9FC);
  static const Color _surfaceColor = Color(0xFFE5E7EB);
  static const Color _inputColor = Color(0xFFEFEFF1);
  static const Color _mutedTextColor = Color(0xFF6B7075);
  static const Color _hintTextColor = Color(0xFF9A9DA0);

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final ChatService _service = ChatService.shared;

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _memberSearchController =
      TextEditingController();

  ChatType _conversationType = ChatType.direct;

  List<_ConversationUser> _selectedMembers = [];
  List<_ConversationUser> _searchResults = [];
  String _memberSearchText = '';
  String? _memberValidationMessage;
  bool _isCreating = false;
  bool _isSearching = false;
  String? _currentUserId;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _loadCurrentUser();
  }

  Future<void> _loadCurrentUser() async {
    final id = await _service.getCurrentUserId();
    if (!mounted) return;
    setState(() => _currentUserId = id);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _titleController.dispose();
    _descriptionController.dispose();
    _memberSearchController.dispose();
    super.dispose();
  }

  List<_ConversationUser> get _filteredUsers {
    return _searchResults
        .where((user) => !_isMemberSelected(user))
        .take(6)
        .toList();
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

    setState(() {
      _memberSearchText = value;
      _memberValidationMessage = null;
    });

    final query = value.trim();
    if (query.isEmpty) {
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
    setState(() => _isSearching = true);

    try {
      final users = await _service.searchUsers(query);
      if (!mounted) return;

      final mapped = <_ConversationUser>[];
      for (final user in users) {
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
        _searchResults = mapped;
        _isSearching = false;
      });

      _loadSearchPhotos(mapped);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
    }
  }

  Future<void> _loadSearchPhotos(List<_ConversationUser> users) async {
    for (final user in users) {
      final bytes = await _service.fetchUserAvatarBytes(user.id);
      if (!mounted || bytes == null || bytes.isEmpty) continue;

      setState(() {
        _searchResults = _searchResults
            .map((item) => item.id == user.id ? item.copyWith(photo: bytes) : item)
            .toList();
        _selectedMembers = _selectedMembers
            .map((item) => item.id == user.id ? item.copyWith(photo: bytes) : item)
            .toList();
      });
    }
  }

  void _selectMember(_ConversationUser user) {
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
        conversation = await _service.getConversation(id);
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
                : 'Could not create the conversation.',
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
      backgroundColor: _backgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            _NewConversationHeader(
              isCreating: _isCreating,
              onBack: () => Navigator.maybePop(context),
              onCreate: _createConversation,
            ),
            const Divider(height: 1, color: Color(0xFFE5E5E8)),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _SectionTitle('CONVERSATION TYPE'),
                      const SizedBox(height: 8),
                      _ConversationTypeSelector(
                        selectedType: _conversationType,
                        onChanged: _setConversationType,
                      ),
                      if (_conversationType == ChatType.group) ...[
                        const SizedBox(height: 24),
                        _ConversationInfoCard(
                          titleController: _titleController,
                          descriptionController: _descriptionController,
                        ),
                      ],
                      const SizedBox(height: 18),
                      _MembersCard(
                        conversationType: _conversationType,
                        selectedMembers: _selectedMembers,
                        filteredUsers: _filteredUsers,
                        searchController: _memberSearchController,
                        validationMessage: _memberValidationMessage,
                        isSearching: _isSearching,
                        searchText: _memberSearchText,
                        onSearchChanged: _onMemberSearchChanged,
                        onSelectMember: _selectMember,
                        onRemoveMember: _removeMember,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _BottomChatsNavigation(
              onTap: () => Navigator.maybePop(context),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewConversationHeader extends StatelessWidget {
  final bool isCreating;
  final VoidCallback onBack;
  final VoidCallback onCreate;

  const _NewConversationHeader({
    required this.isCreating,
    required this.onBack,
    required this.onCreate,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 70,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      color: _NewConversationScreenState._backgroundColor,
      child: Row(
        children: [
          IconButton(
            onPressed: onBack,
            icon: const Icon(
              Icons.arrow_back_rounded,
              color: Color(0xFF303437),
              size: 23,
            ),
            tooltip: 'Back',
          ),
          const SizedBox(width: 2),
          const Text(
            'New Conversation',
            style: TextStyle(
              color: Color(0xFF151719),
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          SizedBox(
            height: 42,
            child: ElevatedButton(
              onPressed: isCreating ? null : onCreate,
              style: ElevatedButton.styleFrom(
                backgroundColor: kChatAccentColor,
                disabledBackgroundColor: kChatAccentColor.withValues(alpha: 0.55),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              child: isCreating
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Create',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(width: 7),
                        Icon(
                          Icons.check_rounded,
                          size: 17,
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: Color(0xFF3F454A),
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
      ),
    );
  }
}

class _ConversationTypeSelector extends StatelessWidget {
  final ChatType selectedType;
  final ValueChanged<ChatType> onChanged;

  const _ConversationTypeSelector({
    required this.selectedType,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFE9E9EB),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ConversationTypeOption(
              label: 'DIRECT',
              icon: Icons.person_outline_rounded,
              isSelected: selectedType == ChatType.direct,
              onTap: () => onChanged(ChatType.direct),
            ),
          ),
          Expanded(
            child: _ConversationTypeOption(
              label: 'GROUP',
              icon: Icons.groups_2_outlined,
              isSelected: selectedType == ChatType.group,
              onTap: () => onChanged(ChatType.group),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConversationTypeOption extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _ConversationTypeOption({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? kChatAccentColor : const Color(0xFF53585D);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: isSelected ? const Color(0xFFE2E2E5) : Colors.transparent,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: color,
              size: 17,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConversationInfoCard extends StatelessWidget {
  final TextEditingController titleController;
  final TextEditingController descriptionController;

  const _ConversationInfoCard({
    required this.titleController,
    required this.descriptionController,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 17),
      decoration: BoxDecoration(
        color: _NewConversationScreenState._surfaceColor,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _RequiredFieldLabel('Title'),
          const SizedBox(height: 8),
          TextFormField(
            controller: titleController,
            cursorColor: kChatAccentColor,
            style: const TextStyle(
              color: Color(0xFF24282C),
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
            decoration: _fieldDecoration(
              hintText: 'e.g., Senior Seminar Cohort B',
            ),
            validator: (value) {
              if ((value ?? '').trim().isEmpty) {
                return 'Title is required.';
              }

              return null;
            },
          ),
          const SizedBox(height: 16),
          const Text(
            'Description',
            style: TextStyle(
              color: Color(0xFF4F565C),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: descriptionController,
            cursorColor: kChatAccentColor,
            minLines: 4,
            maxLines: 5,
            style: const TextStyle(
              color: Color(0xFF24282C),
              fontSize: 14,
              height: 1.35,
              fontWeight: FontWeight.w500,
            ),
            decoration: _fieldDecoration(
              hintText:
                  'Summary of objectives, topic focus, or collaboration scope...',
              contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            ),
          ),
        ],
      ),
    );
  }

  static InputDecoration _fieldDecoration({
    required String hintText,
    EdgeInsetsGeometry contentPadding =
        const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(
        color: _NewConversationScreenState._hintTextColor,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
      filled: true,
      fillColor: _NewConversationScreenState._inputColor,
      contentPadding: contentPadding,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: kChatAccentColor,
          width: 1.3,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: kChatAccentColor,
          width: 1.1,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: kChatAccentColor,
          width: 1.3,
        ),
      ),
    );
  }
}

class _RequiredFieldLabel extends StatelessWidget {
  final String label;

  const _RequiredFieldLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: label,
            style: const TextStyle(
              color: Color(0xFF4F565C),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const TextSpan(
            text: ' *',
            style: TextStyle(
              color: kChatAccentColor,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _MembersCard extends StatelessWidget {
  final ChatType conversationType;
  final List<_ConversationUser> selectedMembers;
  final List<_ConversationUser> filteredUsers;
  final TextEditingController searchController;
  final String? validationMessage;
  final bool isSearching;
  final String searchText;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<_ConversationUser> onSelectMember;
  final ValueChanged<_ConversationUser> onRemoveMember;

  const _MembersCard({
    required this.conversationType,
    required this.selectedMembers,
    required this.filteredUsers,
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
    final helperText = conversationType == ChatType.direct
        ? 'Select one user. This maps to members_ids in the create conversation API.'
        : 'Select at least two users. They will be sent as members_ids.';

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        color: _NewConversationScreenState._surfaceColor,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _RequiredFieldLabel('Members'),
          const SizedBox(height: 4),
          Text(
            helperText,
            style: const TextStyle(
              color: _NewConversationScreenState._mutedTextColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          if (selectedMembers.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: selectedMembers
                  .map(
                    (member) => _SelectedMemberChip(
                      user: member,
                      onRemove: () => onRemoveMember(member),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
          ],
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: _NewConversationScreenState._inputColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.search_rounded,
                  color: Color(0xFF687078),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: searchController,
                    onChanged: onSearchChanged,
                    cursorColor: kChatAccentColor,
                    style: const TextStyle(
                      color: Color(0xFF24282C),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Search users by name or username...',
                      hintStyle: TextStyle(
                        color: _NewConversationScreenState._hintTextColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                if (isSearching)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: kChatAccentColor,
                    ),
                  ),
              ],
            ),
          ),
          if (validationMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              validationMessage!,
              style: const TextStyle(
                color: kChatAccentColor,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Suggested users',
            style: TextStyle(
              color: Color(0xFF4F565C),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (filteredUsers.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 18),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _NewConversationScreenState._inputColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                searchText.trim().isEmpty
                    ? 'Search for a user to add.'
                    : isSearching
                        ? 'Searching...'
                        : 'No users found.',
                style: const TextStyle(
                  color: _NewConversationScreenState._hintTextColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else
            Column(
              children: filteredUsers
                  .map(
                    (user) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _UserSearchResultTile(
                        user: user,
                        onTap: () => onSelectMember(user),
                      ),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }
}

class _SelectedMemberChip extends StatelessWidget {
  final _ConversationUser user;
  final VoidCallback onRemove;

  const _SelectedMemberChip({
    required this.user,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      padding: const EdgeInsets.only(left: 5, right: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFE7EEF3),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFD2DEE6),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _UserAvatar(user: user, size: 26),
          const SizedBox(width: 7),
          Text(
            user.displayName,
            style: const TextStyle(
              color: Color(0xFF2F383E),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 5),
          InkWell(
            onTap: onRemove,
            borderRadius: BorderRadius.circular(10),
            child: const Icon(
              Icons.close_rounded,
              color: Color(0xFF687078),
              size: 16,
            ),
          ),
        ],
      ),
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
    return Material(
      color: _NewConversationScreenState._inputColor,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              _UserAvatar(user: user, size: 36),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF1F2428),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.roleHint.isEmpty
                          ? user.username
                          : '${user.username} • ${user.roleHint}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _NewConversationScreenState._mutedTextColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: kChatAccentColor.withValues(alpha: 0.09),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: kChatAccentColor,
                  size: 19,
                ),
              ),
            ],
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

    if (photo != null && photo.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          photo,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _fallbackAvatar(),
        ),
      );
    }

    return _fallbackAvatar();
  }

  Widget _fallbackAvatar() {
    final initial = user.displayName.trim().isEmpty
        ? '?'
        : user.displayName.trim()[0];

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFD8E4EB),
        shape: BoxShape.circle,
      ),
      child: Text(
        initial.toUpperCase(),
        style: TextStyle(
          color: kChatAccentColor,
          fontSize: size * 0.38,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _BottomChatsNavigation extends StatelessWidget {
  final VoidCallback onTap;

  const _BottomChatsNavigation({
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 70,
      decoration: const BoxDecoration(
        color: _NewConversationScreenState._backgroundColor,
        border: Border(
          top: BorderSide(
            color: Color(0xFFE0E0E3),
            width: 1,
          ),
        ),
      ),
      child: Center(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.chat_bubble_outline_rounded,
                  color: kChatAccentColor,
                  size: 23,
                ),
                SizedBox(height: 4),
                Text(
                  'Chats',
                  style: TextStyle(
                    color: kChatAccentColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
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
