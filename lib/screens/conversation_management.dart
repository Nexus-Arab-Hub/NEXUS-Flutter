import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/chat_service.dart';
import '../widgets/current_user_avatar.dart';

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

  final ChatService _service = ChatService();

  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;

  final TextEditingController _addMemberController = TextEditingController();

  late ChatConversation _chat;
  late ConversationRole _currentUserRole;
  late List<ChatMember> _members;
  final Map<String, Uint8List> _photos = {};

  bool _isSavingInfo = false;
  bool _isAddingMember = false;
  bool _isDeleting = false;
  bool _isLoading = true;

  bool get _isGroup => _chat.type == ChatType.group;

  bool get _isAdminLike => _currentUserRole.isAdminLike;

  bool get _isModerator => _currentUserRole.isModerator;

  bool get _canUpdateInfo => _isAdminLike;

  bool get _canAddMembers => _isGroup && (_isAdminLike || _isModerator);

  bool get _canUpdateRoles => _isGroup && _isAdminLike;

  /// GROUP deletion remains admin-like.
  /// DIRECT deletion is not group-management. The documented endpoint only
  /// says authenticated conversation deletion/archive, so the direct screen can
  /// show this as a normal conversation action.
  bool get _canDeleteConversation => _isGroup ? _isAdminLike : true;

  String get _screenTitle {
    return _isGroup ? 'Group Conversation' : 'Direct Conversation';
  }

  String get _conversationId => _chat.id;

  ChatMember? get _directOtherMember {
    for (final member in _members) {
      if (!member.isMe) {
        return member;
      }
    }

    if (_members.isNotEmpty) {
      return _members.first;
    }

    return null;
  }

  Uint8List? get _directOtherPhoto {
    final member = _directOtherMember;
    if (member == null) return null;
    return _photos[member.userId];
  }

  String get _directDisplayName {
    final memberName = _directOtherMember?.displayName.trim() ?? '';
    if (memberName.isNotEmpty) return memberName;

    final chatName = _chat.name.trim();
    if (chatName.isNotEmpty) return chatName;

    return 'Contact';
  }

  String get _directUsername {
    final username = _directOtherMember?.username.trim() ?? '';
    if (username.isEmpty) return '';
    return username.startsWith('@') ? username : '@$username';
  }

  String get _directEmail {
    return _directOtherMember?.email.trim() ?? '';
  }

  String get _directPhoneNumber {
    return _directOtherMember?.phoneNumber.trim() ?? '';
  }

  String get _directUserId {
    return _directOtherMember?.userId.trim() ?? '';
  }

  String get _directAvatarUrl {
    final memberAvatar = _directOtherMember?.avatarUrl.trim() ?? '';
    if (memberAvatar.isNotEmpty) return memberAvatar;

    final chatAvatar = _chat.avatarUrl.trim();
    if (chatAvatar.isNotEmpty) return chatAvatar;

    return '';
  }

  @override
  void initState() {
    super.initState();

    _chat = widget.chat;
    _currentUserRole = widget.currentUserRole;

    _titleController = TextEditingController(text: widget.chat.name);
    _descriptionController = TextEditingController(
      text: widget.chat.description,
    );

    _members = List<ChatMember>.from(widget.chat.members);
    _loadConversation();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _addMemberController.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _loadConversation() async {
    setState(() => _isLoading = true);

    try {
      final conversation = await _service.getConversation(widget.chat.id);

      ConversationRole myRole = _currentUserRole;
      for (final member in conversation.members) {
        if (member.isMe) {
          myRole = member.role;
          break;
        }
      }

      if (!mounted) return;

      setState(() {
        _chat = conversation;
        _currentUserRole = myRole;
        _members = List<ChatMember>.from(conversation.members);
        _titleController.text = conversation.name;
        _descriptionController.text = conversation.description;
        _isLoading = false;
      });

      _loadPhotos();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnackBar(
        e is ChatServiceException
            ? e.message
            : 'Could not load conversation details.',
      );
    }
  }

  Future<void> _loadPhotos() async {
    for (final member in List<ChatMember>.from(_members)) {
      final bytes = await _service.fetchUserAvatarBytes(member.userId);
      if (!mounted || bytes == null || bytes.isEmpty) continue;
      setState(() => _photos[member.userId] = bytes);
    }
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

    try {
      await _service.updateConversation(
        id: _conversationId,
        title: title,
        description: _descriptionController.text.trim(),
      );

      if (!mounted) return;

      setState(() {
        _isSavingInfo = false;
        _chat = _chat.copyWith(
          name: title,
          description: _descriptionController.text.trim(),
        );
      });

      _showSnackBar('Conversation information updated.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSavingInfo = false);
      _showSnackBar(
        e is ChatServiceException
            ? e.message
            : 'Could not update the conversation.',
      );
    }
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

    try {
      await _service.addUsers(
        conversationId: _conversationId,
        userIds: [userId],
      );

      if (!mounted) return;

      _addMemberController.clear();
      setState(() => _isAddingMember = false);
      await _loadConversation();
      _showSnackBar('Member added.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isAddingMember = false);
      _showSnackBar(
        e is ChatServiceException ? e.message : 'Could not add the member.',
      );
    }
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

    try {
      await _service.removeUsers(
        conversationId: _conversationId,
        userIds: [member.userId],
      );

      if (!mounted) return;

      setState(() {
        _members = _members
            .where((existingMember) => existingMember.userId != member.userId)
            .toList();
      });

      _showSnackBar('${member.displayName} removed.');
    } catch (e) {
      _showSnackBar(
        e is ChatServiceException ? e.message : 'Could not remove the member.',
      );
    }
  }

  Future<void> _changeRole(ChatMember member, ConversationRole newRole) async {
    if (!_canUpdateRoles) return;
    if (member.isMe) return;

    final index = _members.indexWhere(
      (existingMember) => existingMember.userId == member.userId,
    );

    if (index == -1) return;

    try {
      await _service.updateMemberRole(
        conversationId: _conversationId,
        memberId: member.userId,
        role: newRole,
      );

      if (!mounted) return;

      setState(() {
        _members[index] = ChatMember(
          userId: member.userId,
          username: member.username,
          displayName: member.displayName,
          avatarUrl: member.avatarUrl,
          role: newRole,
          isMe: member.isMe,
          email: member.email,
          phoneNumber: member.phoneNumber,
        );
      });

      _showSnackBar('${member.displayName} role changed to ${newRole.label}.');
    } catch (e) {
      _showSnackBar(
        e is ChatServiceException ? e.message : 'Could not change the role.',
      );
    }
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
            'This will delete/archive this conversation.',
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

    try {
      await _service.deleteConversation(_conversationId);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      _showSnackBar(
        e is ChatServiceException
            ? e.message
            : 'Could not delete the conversation.',
      );
    }
  }

  void _openMediaDocs() {
    _showSnackBar(
      'Chat messages support asset_id attachments, but a shared-media listing endpoint is not documented yet.',
    );
  }

  void _showRoleInfo() {
    _showSnackBar('Current role: ${_currentUserRole.label}');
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

  PreferredSizeWidget _buildGroupAppBar() {
    return AppBar(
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
        const Padding(
          padding: EdgeInsets.only(right: 14),
          child: CurrentUserAvatar(radius: 17),
        ),
      ],
    );
  }

  PreferredSizeWidget _buildDirectAppBar() {
    return AppBar(
      backgroundColor: _backgroundColor,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 52,
      centerTitle: true,
      leading: IconButton(
        icon: const Icon(
          Icons.arrow_back_rounded,
          color: _textColor,
          size: 22,
        ),
        onPressed: () => Navigator.maybePop(context),
      ),
      title: const Text(
        'Direct Conversation',
        style: TextStyle(
          color: _textColor,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 14),
          child: _DirectAvatar(
            photo: _directOtherPhoto,
            avatarUrl: _directAvatarUrl,
            size: 34,
            fallbackLabel: _directDisplayName,
          ),
        ),
      ],
    );
  }

  Widget _buildGroupBody() {
    return SingleChildScrollView(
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
            currentUserRole: _currentUserRole,
            members: _members,
            photos: _photos,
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
    );
  }

  Widget _buildDirectBody() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DirectContactInfoSection(
            displayName: _directDisplayName,
            username: _directUsername,
            email: _directEmail,
            phoneNumber: _directPhoneNumber,
            userId: _directUserId,
            avatarUrl: _directAvatarUrl,
            photo: _directOtherPhoto,
            isOnline: _chat.isOnline,
          ),
          const SizedBox(height: 18),
          _DirectSharedMediaSection(
            onTap: _openMediaDocs,
          ),
          const SizedBox(height: 18),
          _DirectActionsSection(
            canDeleteConversation: _canDeleteConversation,
            isDeleting: _isDeleting,
            onDeleteConversation: _deleteConversation,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _backgroundColor,
      appBar: _isGroup ? _buildGroupAppBar() : _buildDirectAppBar(),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: kChatAccentColor),
            )
          : _isGroup
              ? _buildGroupBody()
              : _buildDirectBody(),
    );
  }
}

class _DirectContactInfoSection extends StatelessWidget {
  final String displayName;
  final String username;
  final String email;
  final String phoneNumber;
  final String userId;
  final String avatarUrl;
  final Uint8List? photo;
  final bool isOnline;

  const _DirectContactInfoSection({
    required this.displayName,
    required this.username,
    required this.email,
    required this.phoneNumber,
    required this.userId,
    required this.avatarUrl,
    required this.photo,
    required this.isOnline,
  });

  bool get _hasEmail => email.trim().isNotEmpty;

  bool get _hasPhone => phoneNumber.trim().isNotEmpty;

  bool get _hasUsername => username.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final missing = <String>[];

    if (!_hasUsername) missing.add('username');
    if (!_hasEmail) missing.add('email');
    if (!_hasPhone) missing.add('phone number');

    return _SectionContainer(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _DirectAvatar(
            photo: photo,
            avatarUrl: avatarUrl,
            size: 96,
            fallbackLabel: displayName,
          ),
          const SizedBox(height: 14),
          Text(
            displayName,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF171A1C),
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          if (_hasUsername)
            Text(
              username,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kChatAccentColor,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            )
          else if (userId.isNotEmpty)
            Text(
              userId,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFF5D656B),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          const SizedBox(height: 10),
          _OnlineStatusPill(isOnline: isOnline),
          const SizedBox(height: 18),
          if (_hasEmail || _hasPhone)
            Column(
              children: [
                if (_hasEmail)
                  _DirectInfoRow(
                    icon: Icons.email_outlined,
                    label: 'Email',
                    value: email,
                  ),
                if (_hasEmail && _hasPhone) const SizedBox(height: 8),
                if (_hasPhone)
                  _DirectInfoRow(
                    icon: Icons.phone_outlined,
                    label: 'Phone',
                    value: phoneNumber,
                  ),
              ],
            ),
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 14),
            _MissingDirectDataNotice(missingLabels: missing),
          ],
        ],
      ),
    );
  }
}

class _DirectAvatar extends StatelessWidget {
  final Uint8List? photo;
  final String avatarUrl;
  final double size;
  final String fallbackLabel;

  const _DirectAvatar({
    required this.photo,
    required this.avatarUrl,
    required this.size,
    required this.fallbackLabel,
  });

  @override
  Widget build(BuildContext context) {
    if (photo != null && photo!.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          photo!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(),
        ),
      );
    }

    final trimmedUrl = avatarUrl.trim();

    if (trimmedUrl.startsWith('http://') || trimmedUrl.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          trimmedUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(),
        ),
      );
    }

    if (trimmedUrl.isNotEmpty) {
      return ClipOval(
        child: Image.asset(
          trimmedUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * 2).round(),
          errorBuilder: (_, _, _) => _fallback(),
        ),
      );
    }

    return _fallback();
  }

  Widget _fallback() {
    final initial = fallbackLabel.trim().isEmpty
        ? '?'
        : fallbackLabel.trim()[0].toUpperCase();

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
        style: TextStyle(
          color: kChatAccentColor,
          fontSize: size * 0.36,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _OnlineStatusPill extends StatelessWidget {
  final bool isOnline;

  const _OnlineStatusPill({
    required this.isOnline,
  });

  @override
  Widget build(BuildContext context) {
    final color = isOnline ? const Color(0xFF1E8F5E) : const Color(0xFF687078);
    final background =
        isOnline ? const Color(0xFFE4F5ED) : const Color(0xFFE8E8EB);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            isOnline ? 'Online' : 'Offline',
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _DirectInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DirectInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFEFEFF1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            color: const Color(0xFF4D555B),
            size: 18,
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF5D656B),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF171A1C),
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MissingDirectDataNotice extends StatelessWidget {
  final List<String> missingLabels;

  const _MissingDirectDataNotice({
    required this.missingLabels,
  });

  @override
  Widget build(BuildContext context) {
    final missingText = missingLabels.join(', ');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7E8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFFE9D7AD),
          width: 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: Color(0xFF9A6B00),
            size: 17,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Missing from current conversation/member data: $missingText. '
              'The User profile API documents some of these fields, but this screen only displays them when they are provided by the existing data/service.',
              style: const TextStyle(
                color: Color(0xFF6F5200),
                fontSize: 11.2,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DirectSharedMediaSection extends StatelessWidget {
  final VoidCallback onTap;

  const _DirectSharedMediaSection({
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
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.collections_bookmark_outlined,
                      color: Color(0xFF334047),
                      size: 18,
                    ),
                    const SizedBox(width: 7),
                    const Text(
                      'Media, links and docs',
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
                        color: const Color(0xFFE8E8EB),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'Not available',
                        style: TextStyle(
                          color: Color(0xFF5D656B),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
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
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Chat messages can reference files through asset_id. '
                    'A dedicated shared-media listing endpoint is not documented yet, so no fake media items are shown here.',
                    style: TextStyle(
                      color: Color(0xFF5D656B),
                      fontSize: 11.5,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                    ),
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

class _DirectActionsSection extends StatelessWidget {
  final bool canDeleteConversation;
  final bool isDeleting;
  final VoidCallback onDeleteConversation;

  const _DirectActionsSection({
    required this.canDeleteConversation,
    required this.isDeleting,
    required this.onDeleteConversation,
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
                Icons.tune_rounded,
                color: Color(0xFF334047),
                size: 18,
              ),
              SizedBox(width: 6),
              Text(
                'Conversation actions',
                style: TextStyle(
                  color: Color(0xFF171A1C),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (canDeleteConversation) ...[
            const Text(
              'Delete or archive this direct conversation.',
              style: TextStyle(
                color: Color(0xFF5D656B),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 38,
              child: ElevatedButton.icon(
                onPressed: isDeleting ? null : onDeleteConversation,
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
                        size: 16,
                      ),
                label: Text(
                  isDeleting ? 'Deleting...' : 'Delete Conversation',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      _ConversationManagementScreenState._dangerColor,
                  disabledBackgroundColor:
                      _ConversationManagementScreenState._dangerColor
                          .withValues(alpha: 0.55),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ] else
            const Text(
              'No direct conversation actions are available for your current role.',
              style: TextStyle(
                color: Color(0xFF5D656B),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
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
                        kChatAccentColor.withValues(alpha: 0.55),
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
  final Map<String, Uint8List> photos;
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
    required this.photos,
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
                      photo: photos[member.userId],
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
  final Uint8List? photo;
  final bool canUpdateRole;
  final bool canRemove;
  final VoidCallback onRemove;
  final ValueChanged<ConversationRole> onChangeRole;

  const _MemberTile({
    required this.member,
    required this.photo,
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
            child: _MemberIdentity(member: member, photo: photo),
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
  final Uint8List? photo;

  const _MemberIdentity({
    required this.member,
    required this.photo,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _MemberAvatar(member: member, photo: photo),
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
  final Uint8List? photo;

  const _MemberAvatar({
    required this.member,
    required this.photo,
  });

  @override
  Widget build(BuildContext context) {
    const size = 30.0;

    if (photo != null && photo!.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          photo!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(size),
        ),
      );
    }

    final avatarUrl = member.avatarUrl.trim();

    if (avatarUrl.startsWith('http://') || avatarUrl.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          avatarUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(size),
        ),
      );
    }

    if (avatarUrl.isNotEmpty) {
      return ClipOval(
        child: Image.asset(
          avatarUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: 60,
          errorBuilder: (_, _, _) => _fallback(size),
        ),
      );
    }

    return _fallback(size);
  }

  Widget _fallback(double size) {
    return ClipOval(
      child: Image.asset(
        'assets/images/avatar.jpg',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) {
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
        },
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
                disabledBackgroundColor: _ConversationManagementScreenState
                    ._dangerColor
                    .withValues(alpha: 0.55),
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