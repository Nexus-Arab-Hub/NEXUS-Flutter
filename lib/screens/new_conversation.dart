import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import 'profile_screen.dart';

class NewConversationScreen extends StatefulWidget {
  const NewConversationScreen({super.key});

  @override
  State<NewConversationScreen> createState() => _NewConversationScreenState();
}

class _NewConversationScreenState extends State<NewConversationScreen> {
  static const Color _backgroundColor = Color(0xFFFAF9FC);
  static const Color _surfaceColor = Color(0xFFF5F5F7);
  static const Color _inputColor = Color(0xFFEFEFF1);
  static const Color _mutedTextColor = Color(0xFF6B7075);
  static const Color _hintTextColor = Color(0xFF9A9DA0);
  static const Color _successDotColor = Color(0xFF67D0B1);

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _memberSearchController =
      TextEditingController();

  ChatType _conversationType = ChatType.direct;

  List<_ConversationUser> _selectedMembers = [];
  String _memberSearchText = '';
  String? _memberValidationMessage;
  bool _isCreating = false;

  final List<_ConversationUser> _mockUsers = const [
    _ConversationUser(
      id: '550e8400-e29b-41d4-a716-446655440000',
      username: '@monay_gad',
      displayName: 'Monay Gad',
      roleHint: 'Student',
      avatarUrl: 'assets/images/monay.jpeg',
    ),
    _ConversationUser(
      id: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
      username: '@shahd_ibrahim',
      displayName: 'Shahd Ibrahim',
      roleHint: 'Lab Team',
      avatarUrl: 'assets/images/shahd.jpeg',
    ),
    _ConversationUser(
      id: '11111111-1111-1111-1111-111111111111',
      username: '@manal_mahmoud',
      displayName: 'Manal Mahmoud',
      roleHint: 'Professor',
      avatarUrl: 'assets/images/avatar.jpg',
    ),
    _ConversationUser(
      id: '33333333-3333-3333-3333-333333333333',
      username: '@sandy_feras',
      displayName: 'Sandy Feras',
      roleHint: 'Teaching Assistant',
      avatarUrl: 'assets/images/sandy.jpeg',
    ),
    _ConversationUser(
      id: '44444444-4444-4444-4444-444444444444',
      username: '@amgad_dev',
      displayName: 'Amgad Elsayed',
      roleHint: 'Project Member',
      avatarUrl: 'assets/images/screen.png',
    ),
    _ConversationUser(
      id: '55555555-5555-5555-5555-555555555555',
      username: '@course_admin',
      displayName: 'Course Admin',
      roleHint: 'Workspace Admin',
      avatarUrl: 'assets/images/course.jpeg',
    ),
  ];

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _memberSearchController.dispose();
    super.dispose();
  }

  List<_ConversationUser> get _filteredUsers {
    final query = _memberSearchText.trim().toLowerCase();

    final filtered = query.isEmpty
        ? _mockUsers
        : _mockUsers.where((user) {
            return user.displayName.toLowerCase().contains(query) ||
                user.username.toLowerCase().contains(query) ||
                user.roleHint.toLowerCase().contains(query);
          }).toList();

    return filtered.where((user) => !_isMemberSelected(user)).take(6).toList();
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
    setState(() {
      _memberSearchText = value;
      _memberValidationMessage = null;
    });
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

  Future<void> _createConversation() async {
    final formIsValid = _formKey.currentState?.validate() ?? false;
    final membersAreValid = _validateMembers();

    if (!formIsValid || !membersAreValid) {
      return;
    }

    setState(() => _isCreating = true);

    final payload = _buildCreateConversationPayload();

    // Mock delay only.
    // Future real implementation:
    // POST /api/v1/conversations
    // body: payload
    await Future.delayed(const Duration(milliseconds: 500));

    if (!mounted) return;

    setState(() => _isCreating = false);

    debugPrint('Mock create conversation payload: $payload');

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _conversationType == ChatType.direct
              ? 'Direct conversation is ready as mock data.'
              : 'Group conversation is ready as mock data.',
        ),
        backgroundColor: kChatAccentColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Map<String, dynamic> _buildCreateConversationPayload() {
    final title = _titleController.text.trim();
    final description = _descriptionController.text.trim();

    return {
      'conversation_type': _conversationType == ChatType.group
          ? 'CONVERSATION_TYPE_GROUP'
          : 'CONVERSATION_TYPE_DIRECT',
      'title': title,
      if (description.isNotEmpty) 'description': description,
      'members_ids': _selectedMembers.map((member) => member.id).toList(),
    };
  }

  void _openProfile() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const ProfileScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _backgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            _ChatHubBar(onProfileTap: _openProfile),
            const Divider(height: 1, color: Color(0xFFE9E8EB)),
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
                      const SizedBox(height: 24),
                      _ConversationInfoCard(
                        titleController: _titleController,
                        descriptionController: _descriptionController,
                      ),
                      const SizedBox(height: 18),
                      _MembersCard(
                        conversationType: _conversationType,
                        selectedMembers: _selectedMembers,
                        filteredUsers: _filteredUsers,
                        searchController: _memberSearchController,
                        validationMessage: _memberValidationMessage,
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

class _ChatHubBar extends StatelessWidget {
  final VoidCallback onProfileTap;

  const _ChatHubBar({
    required this.onProfileTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 70,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      color: _NewConversationScreenState._backgroundColor,
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: const BoxDecoration(
              color: _NewConversationScreenState._successDotColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 9),
          const Text(
            'Chat Hub',
            style: TextStyle(
              color: Color(0xFF151719),
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          InkWell(
            onTap: onProfileTap,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                color: kChatAccentColor,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.person_outline_rounded,
                color: Colors.white,
                size: 19,
              ),
            ),
          ),
        ],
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
      height: 66,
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
                disabledBackgroundColor: kChatAccentColor.withOpacity(0.55),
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
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<_ConversationUser> onSelectMember;
  final ValueChanged<_ConversationUser> onRemoveMember;

  const _MembersCard({
    required this.conversationType,
    required this.selectedMembers,
    required this.filteredUsers,
    required this.searchController,
    required this.validationMessage,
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
              child: const Text(
                'No users found.',
                style: TextStyle(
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
                      '${user.username} • ${user.roleHint}',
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
                  color: kChatAccentColor.withOpacity(0.09),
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
    if (user.avatarUrl.trim().isEmpty) {
      return _fallbackAvatar();
    }

    if (user.avatarUrl.startsWith('http://') ||
        user.avatarUrl.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          user.avatarUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _fallbackAvatar(),
        ),
      );
    }

    return ClipOval(
      child: Image.asset(
        user.avatarUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 2).round(),
        errorBuilder: (context, error, stackTrace) => _fallbackAvatar(),
      ),
    );
  }

  Widget _fallbackAvatar() {
    final initial =
        user.displayName.trim().isEmpty ? '?' : user.displayName.trim()[0];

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
  final String avatarUrl;

  const _ConversationUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.roleHint,
    required this.avatarUrl,
  });
}