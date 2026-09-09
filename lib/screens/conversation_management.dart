import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import 'profile_screen.dart';

class ConversationManagementScreen extends StatefulWidget {
  final ChatConversation chat;
  final ConversationRole currentUserRole;

  const ConversationManagementScreen({
    super.key,
    required this.chat,
    this.currentUserRole = ConversationRole.admin,
  });

  @override
  State<ConversationManagementScreen> createState() =>
      _ConversationManagementScreenState();
}

class _ConversationManagementScreenState
    extends State<ConversationManagementScreen> {
  static const Color _backgroundColor = Color(0xFFFAF9FC);
  static const Color _sectionColor = Color(0xFFF4F4F6);
  static const Color _fieldColor = Color(0xFFEFEFF1);
  static const Color _textColor = Color(0xFF171A1C);
  static const Color _mutedTextColor = Color(0xFF5D656B);
  static const Color _dangerColor = Color(0xFFC71920);

  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;

  final TextEditingController _addMemberController = TextEditingController();

  late List<ChatMember> _members;

  bool _isSavingInfo = false;
  bool _isAddingMember = false;
  bool _isDeleting = false;

  bool get _isGroup => widget.chat.type == ChatType.group;

  bool get _isAdminLike => widget.currentUserRole.isAdminLike;

  bool get _isModerator => widget.currentUserRole.isModerator;

  bool get _canUpdateInfo => _isAdminLike;

  bool get _canAddMembers => _isGroup && (_isAdminLike || _isModerator);

  bool get _canUpdateRoles => _isGroup && _isAdminLike;

  bool get _canDeleteConversation => _isAdminLike;

  String get _screenTitle {
    return _isGroup ? 'Group Conversation' : 'Direct Conversation';
  }

  String get _conversationId {
    return widget.chat.id.isEmpty ? 'fcv_882914' : widget.chat.id;
  }

  @override
  void initState() {
    super.initState();

    _titleController = TextEditingController(
      text: widget.chat.name.isEmpty
          ? 'Graduate Thesis Study Group'
          : widget.chat.name,
    );

    _descriptionController = TextEditingController(
      text:
          'Collaborative research workspace for comparative literature analysis, chapter peer-review sessions, and reference pooling for Spring 2025.',
    );

    _members = _buildMockMembers();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _addMemberController.dispose();
    super.dispose();
  }

  List<ChatMember> _buildMockMembers() {
    final currentRole = widget.currentUserRole;

    if (!_isGroup) {
      return [
        ChatMember(
          userId: 'usr_vance_041',
          username: 'usr_vance_041',
          displayName: 'Dr. Helena Vance',
          avatarUrl: 'assets/images/monay.jpeg',
          role: currentRole,
          isMe: true,
        ),
        const ChatMember(
          userId: 'usr_sterling_882',
          username: 'usr_sterling_882',
          displayName: 'Marcus Sterling',
          avatarUrl: 'assets/images/sandy.jpeg',
          role: ConversationRole.member,
        ),
      ];
    }

    return [
      ChatMember(
        userId: 'usr_vance_041',
        username: 'usr_vance_041',
        displayName: 'Dr. Helena Vance',
        avatarUrl: 'assets/images/monay.jpeg',
        role: currentRole,
        isMe: true,
      ),
      const ChatMember(
        userId: 'usr_sterling_882',
        username: 'usr_sterling_882',
        displayName: 'Marcus Sterling',
        avatarUrl: 'assets/images/sandy.jpeg',
        role: ConversationRole.member,
      ),
      const ChatMember(
        userId: 'usr_patel_304',
        username: 'usr_patel_304',
        displayName: 'Amina Patel',
        avatarUrl: 'assets/images/shahd.jpeg',
        role: ConversationRole.member,
      ),
      const ChatMember(
        userId: 'usr_rossi_519',
        username: 'usr_rossi_519',
        displayName: 'Julian Rossi',
        avatarUrl: 'assets/images/avatar.jpg',
        role: ConversationRole.member,
      ),
    ];
  }

  bool _canRemoveMember(ChatMember member) {
    if (!_isGroup) return false;
    if (member.isMe) return false;

    if (_isAdminLike) {
      return true;
    }

    if (_isModerator) {
      return member.role == ConversationRole.member;
    }

    return false;
  }

  Future<void> _updateConversationInfo() async {
    if (!_canUpdateInfo) return;

    final title = _titleController.text.trim();

    if (title.isEmpty) {
      _showSnackBar('Title cannot be empty.');
      return;
    }

    setState(() => _isSavingInfo = true);

    final payload = {
      'title': title,
      'description': _descriptionController.text.trim(),
    };

    /// Mock only.
    ///
    /// Future endpoint:
    /// PUT /api/v1/conversations/{id}
    await Future.delayed(const Duration(milliseconds: 450));

    if (!mounted) return;

    setState(() => _isSavingInfo = false);

    debugPrint('Mock update conversation payload: $payload');

    _showSnackBar('Conversation information updated as mock data.');
  }

  Future<void> _addMember() async {
    if (!_canAddMembers) return;

    final userId = _addMemberController.text.trim();

    if (userId.isEmpty) {
      _showSnackBar('Enter a user ID first.');
      return;
    }

    final alreadyExists = _members.any(
      (member) => member.userId.toLowerCase() == userId.toLowerCase(),
    );

    if (alreadyExists) {
      _showSnackBar('This user is already a member.');
      return;
    }

    setState(() => _isAddingMember = true);

    final payload = {
      'user_ids': [userId],
    };

    /// Mock only.
    ///
    /// Future endpoint:
    /// POST /api/v1/conversations/{id}/members
    await Future.delayed(const Duration(milliseconds: 350));

    if (!mounted) return;

    setState(() {
      _isAddingMember = false;
      _members.add(
        ChatMember(
          userId: userId,
          username: userId,
          displayName: _displayNameFromUserId(userId),
          avatarUrl: 'assets/images/avatar.jpg',
          role: ConversationRole.member,
        ),
      );
      _addMemberController.clear();
    });

    debugPrint('Mock add member payload: $payload');

    _showSnackBar('Member added as mock data.');
  }

  String _displayNameFromUserId(String userId) {
    final cleaned = userId
        .replaceAll('usr_', '')
        .replaceAll('_', ' ')
        .replaceAll('-', ' ')
        .trim();

    if (cleaned.isEmpty) return 'New Member';

    return cleaned
        .split(' ')
        .where((part) => part.isNotEmpty)
        .map((part) {
      if (part.length == 1) return part.toUpperCase();
      return '${part[0].toUpperCase()}${part.substring(1)}';
    }).join(' ');
  }

  Future<void> _removeMember(ChatMember member) async {
    if (!_canRemoveMember(member)) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: _backgroundColor,
          title: const Text('Remove member?'),
          content: Text(
            'Remove ${member.displayName} from this conversation?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text(
                'Cancel',
                style: TextStyle(color: _mutedTextColor),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text(
                'Remove',
                style: TextStyle(
                  color: _dangerColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    final payload = {
      'user_ids': [member.userId],
    };

    /// Mock only.
    ///
    /// Future endpoint:
    /// DELETE /api/v1/conversations/{id}/members
    debugPrint('Mock remove member payload: $payload');

    setState(() {
      _members = _members
          .where((existingMember) => existingMember.userId != member.userId)
          .toList();
    });

    _showSnackBar('${member.displayName} removed as mock data.');
  }

  void _changeRole(ChatMember member, ConversationRole newRole) {
    if (!_canUpdateRoles) return;
    if (member.isMe) return;

    final index = _members.indexWhere(
      (existingMember) => existingMember.userId == member.userId,
    );

    if (index == -1) return;

    final updatedMember = ChatMember(
      userId: member.userId,
      username: member.username,
      displayName: member.displayName,
      avatarUrl: member.avatarUrl,
      role: newRole,
      isMe: member.isMe,
    );

    final payload = {
      'role': newRole.backendValue,
    };

    /// Mock only.
    ///
    /// Future endpoint:
    /// PUT /api/v1/conversations/{id}/members/{memberId}/role
    debugPrint(
      'Mock update member role for ${member.userId}: $payload',
    );

    setState(() {
      _members[index] = updatedMember;
    });

    _showSnackBar('${member.displayName} role changed to ${newRole.label}.');
  }

  Future<void> _deleteConversation() async {
    if (!_canDeleteConversation) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: _backgroundColor,
          title: const Text('Delete conversation?'),
          content: const Text(
            'This will archive/delete the conversation from the local chat list in the future real implementation.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text(
                'Cancel',
                style: TextStyle(color: _mutedTextColor),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text(
                'Delete',
                style: TextStyle(
                  color: _dangerColor,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _isDeleting = true);

    /// Mock only.
    ///
    /// Future endpoint:
    /// DELETE /api/v1/conversations/{id}
    await Future.delayed(const Duration(milliseconds: 500));

    if (!mounted) return;

    setState(() => _isDeleting = false);

    debugPrint('Mock delete conversation id: $_conversationId');

    _showSnackBar('Conversation deleted as mock data.');
  }

  void _openMediaDocs() {
    _showSnackBar('Media, links and docs preview will be connected later.');
  }

  void _openProfile() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const ProfileScreen(),
      ),
    );
  }

  void _showRoleInfo() {
    _showSnackBar('Current role: ${widget.currentUserRole.label}');
  }

  void _showSnackBar(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: kChatAccentColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _backgroundColor,
      appBar: AppBar(
        backgroundColor: _backgroundColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 52,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_rounded,
            color: _textColor,
            size: 22,
          ),
          onPressed: () => Navigator.maybePop(context),
        ),
        titleSpacing: 0,
        title: Text(
          _screenTitle,
          style: const TextStyle(
            color: _textColor,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _showRoleInfo,
            icon: const Icon(
              Icons.info_outline_rounded,
              color: Color(0xFF2D3338),
              size: 19,
            ),
            tooltip: 'Role information',
          ),
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: InkWell(
              onTap: _openProfile,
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
                  size: 18,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ConversationInformationSection(
              conversationId: _conversationId,
              titleController: _titleController,
              descriptionController: _descriptionController,
              canUpdate: _canUpdateInfo,
              isSaving: _isSavingInfo,
              onUpdate: _updateConversationInfo,
            ),
            const SizedBox(height: 18),
            _MediaLinksDocsSection(
              count: 1,
              onTap: _openMediaDocs,
            ),
            const SizedBox(height: 18),
            _MembersSection(
              isGroup: _isGroup,
              currentUserRole: widget.currentUserRole,
              members: _members,
              addMemberController: _addMemberController,
              canAddMembers: _canAddMembers,
              canUpdateRoles: _canUpdateRoles,
              isAddingMember: _isAddingMember,
              canRemoveMember: _canRemoveMember,
              onAddMember: _addMember,
              onRemoveMember: _removeMember,
              onChangeRole: _changeRole,
            ),
            if (_canDeleteConversation) ...[
              const SizedBox(height: 18),
              _DangerZoneSection(
                isDeleting: _isDeleting,
                onDelete: _deleteConversation,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ConversationInformationSection extends StatelessWidget {
  final String conversationId;
  final TextEditingController titleController;
  final TextEditingController descriptionController;
  final bool canUpdate;
  final bool isSaving;
  final VoidCallback onUpdate;

  const _ConversationInformationSection({
    required this.conversationId,
    required this.titleController,
    required this.descriptionController,
    required this.canUpdate,
    required this.isSaving,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    return _SectionContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.forum_outlined,
                color: kChatAccentColor,
                size: 18,
              ),
              const SizedBox(width: 5),
              const Text(
                'Conversation Information',
                style: TextStyle(
                  color: Color(0xFF171A1C),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFE9E9EC),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'ID: $conversationId',
                  style: const TextStyle(
                    color: Color(0xFF5D656B),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const _FieldLabel('Title'),
          const SizedBox(height: 5),
          _ManagementTextField(
            controller: titleController,
            readOnly: !canUpdate,
            maxLines: 1,
          ),
          const SizedBox(height: 11),
          const _FieldLabel('Description'),
          const SizedBox(height: 5),
          _ManagementTextField(
            controller: descriptionController,
            readOnly: !canUpdate,
            maxLines: 4,
          ),
          if (canUpdate) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                height: 36,
                child: ElevatedButton.icon(
                  onPressed: isSaving ? null : onUpdate,
                  icon: isSaving
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(
                          Icons.save_outlined,
                          size: 15,
                        ),
                  label: Text(isSaving ? 'Updating...' : 'Update'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kChatAccentColor,
                    disabledBackgroundColor:
                        kChatAccentColor.withOpacity(0.55),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MediaLinksDocsSection extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _MediaLinksDocsSection({
    required this.count,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return _SectionContainer(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(11),
          child: Container(
            height: 58,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                const Icon(
                  Icons.collections_bookmark_outlined,
                  color: Color(0xFF334047),
                  size: 17,
                ),
                const SizedBox(width: 5),
                const Text(
                  'Media, links and docs',
                  style: TextStyle(
                    color: Color(0xFF171A1C),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                Text(
                  '$count',
                  style: const TextStyle(
                    color: Color(0xFF5D656B),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF5D656B),
                  size: 19,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MembersSection extends StatelessWidget {
  final bool isGroup;
  final ConversationRole currentUserRole;
  final List<ChatMember> members;
  final TextEditingController addMemberController;
  final bool canAddMembers;
  final bool canUpdateRoles;
  final bool isAddingMember;
  final bool Function(ChatMember member) canRemoveMember;
  final VoidCallback onAddMember;
  final ValueChanged<ChatMember> onRemoveMember;
  final void Function(ChatMember member, ConversationRole newRole) onChangeRole;

  const _MembersSection({
    required this.isGroup,
    required this.currentUserRole,
    required this.members,
    required this.addMemberController,
    required this.canAddMembers,
    required this.canUpdateRoles,
    required this.isAddingMember,
    required this.canRemoveMember,
    required this.onAddMember,
    required this.onRemoveMember,
    required this.onChangeRole,
  });

  @override
  Widget build(BuildContext context) {
    return _SectionContainer(
      child: Column(
        children: [
          Row(
            children: [
              const Icon(
                Icons.group_outlined,
                color: Color(0xFF334047),
                size: 18,
              ),
              const SizedBox(width: 5),
              const Text(
                'Members',
                style: TextStyle(
                  color: Color(0xFF171A1C),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8E8EB),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${members.length} participants',
                  style: const TextStyle(
                    color: Color(0xFF4D555B),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (!isGroup) ...[
            const SizedBox(height: 10),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Direct conversations do not support adding or removing extra members.',
                style: TextStyle(
                  color: Color(0xFF5D656B),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          if (canAddMembers) ...[
            const SizedBox(height: 15),
            _AddMemberRow(
              controller: addMemberController,
              isLoading: isAddingMember,
              onAdd: onAddMember,
            ),
          ],
          const SizedBox(height: 14),
          Column(
            children: members
                .map(
                  (member) => Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: _MemberTile(
                      member: member,
                      canUpdateRole: canUpdateRoles && !member.isMe,
                      canRemove: canRemoveMember(member),
                      onRemove: () => onRemoveMember(member),
                      onChangeRole: (role) => onChangeRole(member, role),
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

class _AddMemberRow extends StatelessWidget {
  final TextEditingController controller;
  final bool isLoading;
  final VoidCallback onAdd;

  const _AddMemberRow({
    required this.controller,
    required this.isLoading,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.badge_outlined,
                  color: Color(0xFF5D656B),
                  size: 16,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: TextField(
                    controller: controller,
                    cursorColor: kChatAccentColor,
                    style: const TextStyle(
                      color: Color(0xFF171A1C),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'e.g., usr_academic_912',
                      hintStyle: TextStyle(
                        color: Color(0xFF8C9297),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    onSubmitted: (_) => onAdd(),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 38,
          child: ElevatedButton.icon(
            onPressed: isLoading ? null : onAdd,
            icon: isLoading
                ? const SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF334047),
                    ),
                  )
                : const Icon(
                    Icons.group_add_outlined,
                    size: 15,
                  ),
            label: Text(isLoading ? 'Adding...' : 'Add Member'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD8EAF2),
              disabledBackgroundColor: const Color(0xFFD8EAF2),
              foregroundColor: const Color(0xFF263238),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MemberTile extends StatelessWidget {
  final ChatMember member;
  final bool canUpdateRole;
  final bool canRemove;
  final VoidCallback onRemove;
  final ValueChanged<ConversationRole> onChangeRole;

  const _MemberTile({
    required this.member,
    required this.canUpdateRole,
    required this.canRemove,
    required this.onRemove,
    required this.onChangeRole,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFEDEDEF),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        children: [
          Expanded(
            child: _MemberIdentity(member: member),
          ),
          if (canUpdateRole) ...[
            _RolePopupButton(
              currentRole: member.role,
              onChanged: onChangeRole,
            ),
            const SizedBox(width: 8),
          ],
          if (canRemove)
            TextButton.icon(
              onPressed: onRemove,
              icon: const Icon(
                Icons.person_remove_outlined,
                size: 14,
              ),
              label: const Text('Remove'),
              style: TextButton.styleFrom(
                foregroundColor: kChatAccentColor,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MemberIdentity extends StatelessWidget {
  final ChatMember member;

  const _MemberIdentity({
    required this.member,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _MemberAvatar(member: member),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      member.isMe
                          ? '${member.displayName} (You)'
                          : member.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF171A1C),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  _RoleBadge(role: member.role),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                member.username.isEmpty ? member.userId : member.username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF5D656B),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MemberAvatar extends StatelessWidget {
  final ChatMember member;

  const _MemberAvatar({
    required this.member,
  });

  @override
  Widget build(BuildContext context) {
    const size = 30.0;
    final avatarUrl = member.avatarUrl.trim();

    if (avatarUrl.isEmpty) {
      return _fallback(size);
    }

    if (avatarUrl.startsWith('http://') || avatarUrl.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          avatarUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fallback(size),
        ),
      );
    }

    return ClipOval(
      child: Image.asset(
        avatarUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: 60,
        errorBuilder: (_, __, ___) => _fallback(size),
      ),
    );
  }

  Widget _fallback(double size) {
    final initial = member.displayName.trim().isEmpty
        ? '?'
        : member.displayName.trim()[0].toUpperCase();

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFD8E4EB),
        shape: BoxShape.circle,
      ),
      child: Text(
        initial,
        style: const TextStyle(
          color: kChatAccentColor,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _RoleBadge extends StatelessWidget {
  final ConversationRole role;

  const _RoleBadge({
    required this.role,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 6,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFE2E2E5),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        role.badgeLabel,
        style: const TextStyle(
          color: Color(0xFF4E565C),
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _RolePopupButton extends StatelessWidget {
  final ConversationRole currentRole;
  final ValueChanged<ConversationRole> onChanged;

  const _RolePopupButton({
    required this.currentRole,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ConversationRole>(
      tooltip: 'Change role',
      onSelected: onChanged,
      itemBuilder: (context) {
        return const [
          PopupMenuItem(
            value: ConversationRole.admin,
            child: Text('Make admin'),
          ),
          PopupMenuItem(
            value: ConversationRole.moderator,
            child: Text('Make moderator'),
          ),
          PopupMenuItem(
            value: ConversationRole.member,
            child: Text('Make member'),
          ),
        ];
      },
      child: Icon(
        Icons.admin_panel_settings_outlined,
        color: currentRole == ConversationRole.admin
            ? kChatAccentColor
            : const Color(0xFF5D656B),
        size: 17,
      ),
    );
  }
}

class _DangerZoneSection extends StatelessWidget {
  final bool isDeleting;
  final VoidCallback onDelete;

  const _DangerZoneSection({
    required this.isDeleting,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return _SectionContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: Color(0xFFC71920),
                size: 18,
              ),
              SizedBox(width: 5),
              Text(
                'Danger Zone',
                style: TextStyle(
                  color: Color(0xFFC71920),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Delete this conversation.',
            style: TextStyle(
              color: Color(0xFF5D656B),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 36,
            child: ElevatedButton.icon(
              onPressed: isDeleting ? null : onDelete,
              icon: isDeleting
                  ? const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(
                      Icons.delete_outline_rounded,
                      size: 15,
                    ),
              label: Text(
                isDeleting ? 'Deleting...' : 'Delete Conversation',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    _ConversationManagementScreenState._dangerColor,
                disabledBackgroundColor:
                    _ConversationManagementScreenState._dangerColor
                        .withOpacity(0.55),
                foregroundColor: Colors.white,
                elevation: 0,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionContainer extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _SectionContainer({
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(14, 13, 14, 13),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: _ConversationManagementScreenState._sectionColor,
        borderRadius: BorderRadius.circular(11),
      ),
      child: child,
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String label;

  const _FieldLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: Color(0xFF4C545A),
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _ManagementTextField extends StatelessWidget {
  final TextEditingController controller;
  final bool readOnly;
  final int maxLines;

  const _ManagementTextField({
    required this.controller,
    required this.readOnly,
    required this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      readOnly: readOnly,
      maxLines: maxLines,
      cursorColor: kChatAccentColor,
      style: const TextStyle(
        color: Color(0xFF202427),
        fontSize: 12.5,
        height: 1.35,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: _ConversationManagementScreenState._fieldColor,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 13,
          vertical: maxLines > 1 ? 12 : 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: const BorderSide(
            color: kChatAccentColor,
            width: 1.2,
          ),
        ),
      ),
    );
  }
}