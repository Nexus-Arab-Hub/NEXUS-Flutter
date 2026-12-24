import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../utils/user_messages.dart';
import '../models/chat_models.dart';
import '../services/people_directory.dart';
import '../services/chat_list_marks.dart';
import '../services/chat_service.dart';
import '../services/user_avatar_cache.dart';
import '../services/user_service.dart';
import '../widgets/conversation_avatar.dart';
import '../widgets/add_conversation_member_sheet.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'conversation_media_screen.dart';
import '../navigation/direct_chat_navigation.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';
import '../utils/text_direction.dart';

/// Role-change rules mirroring the messaging service's UpdateMemberRole:
/// only group conversations, only an admin/owner may change roles, never
/// their own, an admin cannot change another admin, and only the owner may
/// change the owner's role. Offering anything else only produces a 403.
class ConversationRolePermissions {
  const ConversationRolePermissions._();

  static bool canChangeRole({
    required bool isGroup,
    required ConversationRole actor,
    required ChatMember target,
  }) {
    if (!isGroup || target.isMe || !actor.isAdminLike) return false;
    if (target.role == ConversationRole.owner) {
      return actor == ConversationRole.owner;
    }
    if (target.role == ConversationRole.admin &&
        actor == ConversationRole.admin) {
      return false;
    }
    return true;
  }
}

class ConversationManagementScreen extends StatefulWidget {
  final ChatConversation chat;
  final ConversationRole currentUserRole;

  const ConversationManagementScreen({
    super.key,
    required this.chat,
    // Least-privilege default: callers that do not know the viewer's role
    // must not get an admin UI. The loaded conversation overrides this
    // with the real role in _loadConversation() anyway.
    this.currentUserRole = ConversationRole.member,
    this.service,
  });

  /// Defaults to [ChatService.shared] (tests pass their own).
  final ChatService? service;

  /// What the screen closes with when Search is tapped: whoever opened it
  /// shows the chat with its search open.
  static const openSearch = 'open-search';

  @visibleForTesting
  static int calculateMediaCount(List<ChatMessage> messages) =>
      ConversationMediaIndex.fromMessages(messages).count;

  @override
  State<ConversationManagementScreen> createState() =>
      _ConversationManagementScreenState();
}

class _ConversationManagementScreenState
    extends State<ConversationManagementScreen> {

  late final ChatService _service = widget.service ?? ChatService.shared;

  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;

  late ChatConversation _chat;
  late ConversationRole _currentUserRole;
  late List<ChatMember> _members;
  final Map<String, Uint8List> _photos = {};

  bool _isSavingInfo = false;
  bool _isDeleting = false;
  int _mediaCount = 0;
  List<_SharedItemPreview> _sharedItems = const [];

  /// The phone's copy was read (or could not be): until then neither the
  /// media section nor its button is drawn, so nothing jumps.
  bool _mediaChecked = false;
  int _mediaLoadGeneration = 0;

  /// The screen draws at once from what the phone has; these say how far
  /// the private profile fields (bio, email, phone) can be trusted:
  /// confirmed by the server this visit, cached recently enough
  /// ([ChatService.profileFreshFor]), or neither (shown as pending).
  bool _detailsConfirmed = false;
  Set<String> _freshProfileIds = const {};

  /// The server refresh failed (e.g. offline): pending fields say so.
  bool _refreshFailed = false;

  bool get _isGroup => _chat.type == ChatType.group;

  bool get _isAdminLike => _currentUserRole.isAdminLike;

  bool get _canUpdateInfo => _isAdminLike;

  // Conversation roles are member|admin|owner only (there is no
  // moderator); member-management is restricted to admin-likes.
  bool get _canAddMembers => _isGroup && _isAdminLike;

  bool get _canUpdateRoles => _isGroup && _isAdminLike;

  /// DELETE /api/v1/conversations/{id} is a hard delete restricted to
  /// admin/owner for BOTH group and direct conversations (the backend has no
  /// archived state). A direct member who is not admin/owner always gets 403,
  /// so the action must stay gated on an admin-like role everywhere.
  bool get _canDeleteConversation => _isAdminLike;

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

    return context.l10n.contact;
  }

  String get _directUsername {
    final username = _directOtherMember?.username.trim() ?? '';
    if (username.isEmpty) return '';
    return username.startsWith('@') ? username : '@$username';
  }

  String get _directEmail {
    return _directOtherMember?.email.trim() ?? '';
  }

  String get _directPhone {
    return _directOtherMember?.phoneNumber.trim() ?? '';
  }

  String get _directBio {
    return _directOtherMember?.bio.trim() ?? '';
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

    PrivacySettingsStore.ensureLoaded();
    PrivacySettingsStore.notifier.addListener(_onPrivacyChanged);

    _titleController = TextEditingController(text: widget.chat.name);
    _descriptionController = TextEditingController(
      text: widget.chat.description,
    );

    // Instant first frame: name, username, role and members as passed in;
    // private fields wait for a trusted source (see _detailsKnownFor).
    _members = [
      for (final m in widget.chat.members)
        m.copyWith(email: '', phoneNumber: '', bio: ''),
    ];
    // Photos already in memory (shown in the chat header / list).
    for (final m in _members) {
      final photo = UserAvatarCache.instance.cachedPhotoFor(m.userId);
      if (photo != null && photo.isNotEmpty) _photos[m.userId] = photo;
    }

    // All independent, none blocks the screen: the cached profile details,
    // the photos (avatar cache), the media count (local only) and the
    // server refresh.
    unawaited(_loadCachedDetails());
    unawaited(_loadPhotos());
    unawaited(_loadMediaCount());
    unawaited(_loadConversation());
    if (!_isGroup) unawaited(_loadPins());
  }

  /// Fills in what this account's local copy knows, without the network.
  Future<void> _loadCachedDetails() async {
    final cached = await _service.getCachedConversationDetails(widget.chat.id);
    if (cached == null || !mounted || _detailsConfirmed) return;
    final byId = {for (final m in cached.conversation.members) m.userId: m};
    setState(() {
      _freshProfileIds = cached.freshProfileIds;
      _members = [
        for (final m in _members)
          if (byId[m.userId] case final local?)
            m.copyWith(
              username: m.username.trim().isNotEmpty ? m.username : local.username,
              displayName: m.displayName.trim().isNotEmpty
                  ? m.displayName
                  : local.displayName,
              email: local.email,
              phoneNumber: local.phoneNumber,
              bio: local.bio,
            )
          else
            m,
        // Members known locally but missing from what was passed in.
        for (final local in cached.conversation.members)
          if (!_members.any((m) => m.userId == local.userId)) local,
      ];
    });
  }

  bool _detailsKnownFor(ChatMember? member) =>
      member != null &&
      (_detailsConfirmed || _freshProfileIds.contains(member.userId));

  void _onPrivacyChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    PrivacySettingsStore.notifier.removeListener(_onPrivacyChanged);
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  /// Reloads the conversation from the server, in the background: what is
  /// shown stays on screen meanwhile and if it fails. Returns true when the
  /// member list now reflects the server's state, false when the reload
  /// failed (the server-only fetch makes that answer truthful: the old
  /// call quietly fell back to the cache when offline).
  Future<bool> _loadConversation() async {
    try {
      final conversation =
          await _service.getConversationFromServer(widget.chat.id);

      ConversationRole myRole = _currentUserRole;
      for (final member in conversation.members) {
        if (member.isMe) {
          myRole = member.role;
          break;
        }
      }

      if (!mounted) return false;

      setState(() {
        _chat = conversation;
        _currentUserRole = myRole;
        // The server's answer replaces every field, so a detail the person
        // no longer shares disappears here.
        _members = List<ChatMember>.from(conversation.members);
        // Don't overwrite what the user is typing in the group fields.
        if (!_isSavingInfo) {
          _titleController.text = conversation.name;
          _descriptionController.text = conversation.description;
        }
        _detailsConfirmed = true;
        _refreshFailed = false;
      });

      _loadPhotos();
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _refreshFailed = true);
      // Not reaching the server keeps the cached screen quietly (the old
      // call fell back to the cache too); an authoritative refusal — the
      // conversation is gone or we were removed — is still reported.
      final status = e is ChatServiceException ? e.statusCode : null;
      if (status == 403 || status == 404) {
        _showSnackBar(
          userMessageFor(e, fallback: context.l10n.couldNotLoadConversationDetails),
        );
      }
      return false;
    }
  }

  /// All members at once: the shared cache serves known photos without the
  /// network and shares concurrent requests.
  Future<void> _loadPhotos() async {
    final ids = {
      for (final member in _members)
        if (member.userId.isNotEmpty) member.userId,
    };
    await Future.wait(ids.map((userId) async {
      final bytes = await _service.fetchUserAvatarBytes(userId);
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        // Removed photo: back to the placeholder.
        if (_photos.containsKey(userId)) {
          setState(() => _photos.remove(userId));
        }
        return;
      }
      if (identical(_photos[userId], bytes)) return;
      setState(() => _photos[userId] = bytes);
    }));
  }

  Future<void> _loadMediaCount() async {
    final generation = ++_mediaLoadGeneration;
    try {
      final messages = await _service.loadCachedMessages(
        _conversationId,
        resolveMissingMetadata: false,
      );
      if (!mounted || generation != _mediaLoadGeneration) return;

      final index = ConversationMediaIndex.fromMessages(messages);
      final entries = [
        for (final item in index.media.take(3))
          (
            at: item.createdAt,
            tab: ConversationMediaTab.media,
            label: item.fileName,
            media: item,
          ),
        for (final item in index.links.take(3))
          (
            at: item.createdAt,
            tab: ConversationMediaTab.links,
            label: item.domain,
            media: null,
          ),
        for (final item in index.documents.take(3))
          (
            at: item.createdAt,
            tab: ConversationMediaTab.docs,
            label: item.fileName,
            media: null,
          ),
      ]..sort((a, b) => b.at.compareTo(a.at));
      final previews = [
        for (final entry in entries.take(3))
          _SharedItemPreview(
            tab: entry.tab,
            // A photo speaks for itself; its file name is an internal one.
            label: entry.tab == ConversationMediaTab.media
                ? ''
                : entry.label.isNotEmpty
                ? entry.label
                : context.l10n.sharedMedia,
            isVideo: entry.media?.isVideo ?? false,
            thumbnail: entry.media == null
                ? null
                : loadConversationThumbnail(_service, entry.media!),
          ),
      ];
      setState(() {
        _mediaCount = index.count;
        _sharedItems = previews;
        _mediaChecked = true;
      });
    } catch (_) {
      if (mounted) setState(() => _mediaChecked = true);
    }
  }

  bool _canRemoveMember(ChatMember member) {
    if (!_isGroup) return false;
    if (member.isMe) return false;
    if (!_isAdminLike) return false;

    // Contract: an admin CANNOT remove another admin or the owner — the
    // backend rejects it; only the owner may remove an admin.
    if (member.role.isAdminLike) {
      return _currentUserRole == ConversationRole.owner;
    }

    return true;
  }

  /// Saves a new name / description (PATCH conversation). Returns whether
  /// it was saved; the edit sheet stays open on failure.
  Future<bool> _updateConversationInfo(String rawTitle, String rawDesc) async {
    if (!_canUpdateInfo) return false;

    final title = rawTitle.trim();
    final description = rawDesc.trim();
    if (title.isEmpty) {
      _showSnackBar(context.l10n.titleCannotBeEmpty);
      return false;
    }

    setState(() => _isSavingInfo = true);
    try {
      await _service.updateConversation(
        id: _conversationId,
        title: title,
        description: description,
      );
      if (!mounted) return true;
      setState(() {
        _isSavingInfo = false;
        _titleController.text = title;
        _descriptionController.text = description;
        _chat = _chat.copyWith(name: title, description: description);
      });
      _showSnackBar(context.l10n.groupUpdated);
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _isSavingInfo = false);
      _showSnackBar(
        userMessageFor(e, fallback: context.l10n.couldNotUpdateTheConversation),
      );
      return false;
    }
  }

  /// Name and description in a small sheet, opened from "Edit group",
  /// instead of a form that is always open on the info page.
  Future<void> _openEditGroup() async {
    if (!_canUpdateInfo) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EditGroupSheet(
        initialTitle: _chat.name,
        initialDescription: _chat.description,
        onSave: _updateConversationInfo,
      ),
    );
  }

  /// Tap on a member: what you can do with them, and nothing else.
  Future<void> _openMemberActions(ChatMember member) async {
    if (member.isMe) return;
    final l10n = context.l10n;
    final name = _memberName(member);
    final canRole = _canUpdateRoles &&
        ConversationRolePermissions.canChangeRole(
          isGroup: _isGroup,
          actor: _currentUserRole,
          target: member,
        );
    final choice = await showNexusActionSheet<String>(
      context,
      title: name,
      subtitle: member.role.isAdminLike ? member.role.labelIn(l10n) : null,
      actions: [
        NexusSheetAction(
          value: 'message',
          icon: Icons.chat_bubble_outline_rounded,
          label: l10n.messageAction,
          tone: NexusTone.maroon,
        ),
        if (canRole && member.role != ConversationRole.admin)
          NexusSheetAction(
            value: 'admin',
            icon: Icons.shield_outlined,
            label: l10n.makeAdmin,
            tone: NexusTone.neutral,
          ),
        if (canRole && member.role != ConversationRole.member)
          NexusSheetAction(
            value: 'member',
            icon: Icons.person_outline_rounded,
            label: l10n.makeMember,
            tone: NexusTone.neutral,
          ),
        if (_canRemoveMember(member))
          NexusSheetAction(
            value: 'remove',
            icon: Icons.person_remove_outlined,
            label: l10n.remove,
            danger: true,
          ),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'message':
        await _messageMember(member);
      case 'admin':
        await _changeRole(member, ConversationRole.admin);
      case 'member':
        await _changeRole(member, ConversationRole.member);
      case 'remove':
        await _removeMember(member);
    }
  }

  Future<void> _messageMember(ChatMember member) => openDirectChat(
        context,
        userId: member.userId,
        name: _memberName(member),
        username: member.username,
        service: _service,
      );

  String _memberName(ChatMember m) {
    if (m.displayName.trim().isNotEmpty) return m.displayName.trim();
    if (m.username.trim().isNotEmpty) return m.username.trim();
    return context.l10n.member;
  }

  /// Opens the "Add people" sheet (classmates listed, search for anyone,
  /// multi-select) and adds everyone picked in ONE request.
  ///
  /// The ids sent to the server are the `id`s of listed people; nothing is
  /// typed or constructed. Admin/owner-only (see [_canAddMembers]),
  /// enforced again by the server.
  Future<void> _addMember() async {
    if (!_canAddMembers) return;

    String? myUserId;
    for (final member in _members) {
      if (member.isMe) {
        myUserId = member.userId;
        break;
      }
    }

    final added = await showModalBottomSheet<List<ChatUserSummary>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(
        alpha: NexusScope.of(context).isDark ? .5 : .22,
      ),
      builder: (sheetContext) => AddConversationMemberSheet(
        search: _service.searchUsers,
        loadSuggestions: PeopleDirectory.instance.people,
        existingMemberIds: _members.map((member) => member.userId).toSet(),
        currentUserId: myUserId,
        onAdd: (users) => _service.addUsers(
          conversationId: _conversationId,
          userIds: [for (final u in users) u.id],
        ),
      ),
    );

    // Dismissed, or the add failed (the sheet showed the error and stayed
    // open until the user closed it): membership is unchanged.
    if (added == null || added.isEmpty || !mounted) return;

    final refreshed = await _loadConversation();
    if (!mounted || !refreshed) {
      // The add itself succeeded; only the list refresh failed (and has
      // already shown its own error).
      return;
    }

    // The backend answers success even for an id it treats as already a
    // member, so confirm each person is really in the refreshed list.
    final l10n = context.l10n;
    String nameOf(ChatUserSummary u) =>
        u.displayName.trim().isNotEmpty ? u.displayName : u.username;
    final missing = [
      for (final u in added)
        if (!_members.any(
            (m) => m.userId.toLowerCase() == u.id.toLowerCase()))
          u,
    ];
    if (missing.isNotEmpty) {
      _showSnackBar(l10n.serverDidNotAdd(nameOf(missing.first)));
    } else if (added.length == 1) {
      _showSnackBar(l10n.personAdded(nameOf(added.single)));
    } else {
      _showSnackBar(l10n.peopleAdded(added.length));
    }
  }

  Future<void> _removeMember(ChatMember member) async {
    if (!_canRemoveMember(member)) return;

    final confirmed = await showNexusConfirmDialog(
      context,
      title: context.l10n.removeMember,
      message: context.l10n.removeFromConversation(member.displayName),
      confirmLabel: context.l10n.remove,
      icon: Icons.person_remove_outlined,
      danger: true,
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

      _showSnackBar(currentL10n().memberRemoved(member.displayName));
    } catch (e) {
      _showSnackBar(
        userMessageFor(e, fallback: currentL10n().couldNotRemoveTheMember),
      );
    }
  }

  Future<void> _changeRole(ChatMember member, ConversationRole newRole) async {
    if (!_canUpdateRoles) return;
    if (!ConversationRolePermissions.canChangeRole(
      isGroup: _isGroup,
      actor: _currentUserRole,
      target: member,
    )) {
      return;
    }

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
          bio: member.bio,
        );
      });

      _showSnackBar(
          context.l10n.roleChangedTo(_memberName(member), newRole.label));
    } catch (e) {
      _showSnackBar(
        userMessageFor(e, fallback: context.l10n.couldNotChangeTheRole),
      );
    }
  }

  Future<void> _deleteConversation() async {
    if (!_canDeleteConversation) return;

    // Hard delete for all members — the backend has no archive state.
    final confirmed = await showNexusConfirmDialog(
      context,
      title: context.l10n.deleteConversation,
      message:
          context.l10n.thisWillPermanentlyDeleteThisConversation,
      confirmLabel: context.l10n.delete,
      icon: Icons.delete_outline_rounded,
      danger: true,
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
        userMessageFor(e, fallback: context.l10n.couldNotDeleteTheConversation),
      );
    }
  }

  /// Pinned chats are kept per account; normally the Chats list has them.
  Future<void> _loadPins() async {
    final me = await _service.getCurrentUserId();
    if (me != null) await ChatListMarks.ensureLoaded(me);
  }

  /// What can be done with a person's chat, one tap each.
  Widget _directActions() => Row(
    children: [
      Expanded(
        child: _QuickAction(
          key: const ValueKey('direct-search'),
          icon: Icons.search_rounded,
          label: context.l10n.infoSearch,
          onTap: () => Navigator.of(
            context,
          ).pop(ConversationManagementScreen.openSearch),
        ),
      ),
      Expanded(
        child: _QuickAction(
          key: const ValueKey('direct-media'),
          icon: Icons.photo_library_outlined,
          label: context.l10n.mediaTabMedia,
          onTap: () => _openMediaDocs(ConversationMediaTab.media),
        ),
      ),
      Expanded(
        child: ValueListenableBuilder(
          valueListenable: ChatListMarks.marks,
          builder: (context, _, _) {
            final pinned = ChatListMarks.isPinned(_chat.id);
            return _QuickAction(
              key: const ValueKey('direct-pin'),
              icon: pinned
                  ? Icons.push_pin_rounded
                  : Icons.push_pin_outlined,
              label: pinned ? context.l10n.infoUnpin : context.l10n.infoPin,
              onTap: () => ChatListMarks.setPinned(_chat.id, !pinned),
            );
          },
        ),
      ),
    ],
  );

  void _openMediaDocs(ConversationMediaTab tab) {
    Navigator.of(context)
        .push(
      nexusPushRoute((context) => ConversationMediaScreen(
        chat: _chat, initialTab: tab, service: _service,
      )),
    )
        .then((_) {
      if (mounted) _loadMediaCount();
    });
  }

  void _showSnackBar(String message) {
    if (!mounted) return;

    showNexusSnack(context, message);
  }

  String get _headerName => _isGroup
      ? (_chat.name.trim().isEmpty ? context.l10n.group : _chat.name.trim())
      : _directDisplayName;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          bottom: false,
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              children: [
                RiseIn(
                  offsetY: 8,
                  child: NexusTopRow(
                    title: context.l10n.conversationInfo,
                    onBack: () => Navigator.maybePop(context),
                  ),
                ),
                const SizedBox(height: 18),
                // Always the real content: drawn from the local copy at
                // once, refreshed in place when the server answers.
                ...[
                  RiseIn(
                    delay: const Duration(milliseconds: 60),
                    child: _profileHeader(p),
                  ),
                  const SizedBox(height: 18),
                  if (!_isGroup)
                    RiseIn(
                      delay: const Duration(milliseconds: 110),
                      child: _DirectContactInfoSection(
                        username: _directUsername,
                        email: _directEmail,
                        phoneNumber: _directPhone,
                        bio: _directBio,
                        detailsKnown: _detailsKnownFor(_directOtherMember),
                        refreshFailed: _refreshFailed,
                      ),
                    ),
                  // Above the members: a large group's list is long.
                  if (_sharedItems.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    RiseIn(
                      delay: const Duration(milliseconds: 160),
                      child: _MediaLinksDocsSection(
                        count: _mediaCount,
                        onlyStickers: false,
                        previews: _sharedItems,
                        onTap: _openMediaDocs,
                      ),
                    ),
                  ],
                  if (_isGroup) ...[
                    RiseIn(
                      delay: const Duration(milliseconds: 110),
                      child: _MembersSection(
                        members: _members,
                        photos: _photos,
                        onOpenMember: _openMemberActions,
                        onMessageMember: _messageMember,
                      ),
                    ),
                  ],
                  if (_canDeleteConversation) ...[
                    const SizedBox(height: 18),
                    RiseIn(
                      delay: const Duration(milliseconds: 260),
                      child: _DangerZoneSection(
                        isGroup: _isGroup,
                        isDeleting: _isDeleting,
                        onDelete: _deleteConversation,
                      ),
                    ),
                  ],
                ],
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _profileHeader(NexusPalette p) {
    final name = _headerName;
    final showMediaButton = _mediaChecked && _sharedItems.isEmpty;
    final photo = _isGroup ? null : _directOtherPhoto;
    final url = _isGroup ? _chat.avatarUrl.trim() : _directAvatarUrl;
    final colors = nexusToneColors(
      nexusToneFor(
        conversationToneKey(_chat.copyWith(members: _members)),
      ),
      p,
    );

    Widget face() {
      final fallback = Container(
        color: colors.bg,
        alignment: Alignment.center,
        child: _isGroup
            ? GroupConversationAvatar(
                conversationId: _chat.id,
                size: 84,
                name: name,
              )
            : Text(
                nexusInitials(name),
                style: AppTypography.asSerif(TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                )),
              ),
      );
      if (photo != null && photo.isNotEmpty) {
        return Image.memory(
          photo,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        );
      }
      if (url.startsWith('http://') || url.startsWith('https://')) {
        return Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        );
      }
      return fallback;
    }

    return Column(
      children: [
        NexusAvatarRing(size: 96, ringWidth: 3, child: face()),
        const SizedBox(height: 12),
        ContentText(
          name,
          textAlign: TextAlign.center,
          style: AppTypography.asSerif(TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: -.44,
            color: p.ink,
          )),
        ),
        if (!_isGroup && _directUsername.isNotEmpty) ...[
          const SizedBox(height: 2),
          ContentText(
            _directUsername,
            textAlign: TextAlign.center,
            style: NexusText.small(p),
          ),
        ],
        if (_isGroup) ...[
          const SizedBox(height: 2),
          Text(
            context.l10n.groupMembersCount(_members.length),
            style: NexusText.small(p),
          ),
          if (_chat.description.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              _chat.description.trim(),
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: NexusText.body(p),
            ),
          ],
          // The things people come here to do, one tap each (only what your
          // role allows). Media has its own section below once there is any.
          if (_canAddMembers || _canUpdateInfo || showMediaButton) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                if (_canAddMembers)
                  Expanded(
                    child: _QuickAction(
                      key: const ValueKey('open-add-member'),
                      icon: Icons.person_add_alt_1_rounded,
                      label: context.l10n.addPeopleTitle,
                      onTap: _addMember,
                    ),
                  ),
                if (_canUpdateInfo)
                  Expanded(
                    child: _QuickAction(
                      key: const ValueKey('group-edit'),
                      icon: Icons.edit_outlined,
                      label: context.l10n.editGroup,
                      busy: _isSavingInfo,
                      onTap: _openEditGroup,
                    ),
                  ),
                if (showMediaButton)
                  Expanded(
                    child: _QuickAction(
                      key: const ValueKey('group-media'),
                      icon: Icons.photo_library_outlined,
                      label: context.l10n.mediaAndFiles,
                      onTap: () => _openMediaDocs(ConversationMediaTab.media),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
          ],
        ] else ...[
          const SizedBox(height: 16),
          _directActions(),
          const SizedBox(height: 4),
        ],
      ],
    );
  }
}

class _DirectContactInfoSection extends StatelessWidget {
  /// The phone number is hidden from Contact Info for now. Set to true to
  /// show the Phone row again (it is still loaded with the profile).
  static const bool showPhone = false;

  final String username;
  final String email;
  final String phoneNumber;
  final String bio;

  /// Whether empty fields are known to be empty ("Not shared"); otherwise
  /// they are still being checked (or unavailable offline) and must not
  /// claim anything.
  final bool detailsKnown;
  final bool refreshFailed;

  const _DirectContactInfoSection({
    required this.username,
    required this.email,
    this.phoneNumber = '',
    this.bio = '',
    this.detailsKnown = true,
    this.refreshFailed = false,
  });

  @override
  Widget build(BuildContext context) {
    String shown(String value, String emptyText) {
      final v = value.trim();
      if (v.isNotEmpty) return v;
      if (detailsKnown) return emptyText;
      return refreshFailed ? context.l10n.notAvailableOffline : '…';
    }

    final rows = <Widget>[
      _DirectInfoRow(
        icon: Icons.info_outline_rounded,
        tone: NexusTone.maroon,
        label: context.l10n.bio,
        value: shown(bio, context.l10n.noBioYet),
        maxLines: 3,
      ),
      _DirectInfoRow(
        icon: Icons.mail_outline_rounded,
        tone: NexusTone.blue,
        label: context.l10n.email,
        value: shown(email, context.l10n.notShared),
      ),
      if (showPhone)
        _DirectInfoRow(
          icon: Icons.phone_outlined,
          tone: NexusTone.mint,
          label: context.l10n.phone,
          value: shown(phoneNumber, context.l10n.notShared),
        ),
    ];
    return GlassSurface(
      radius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _DirectInfoRow extends StatelessWidget {
  final IconData icon;
  final NexusTone tone;
  final String label;
  final String value;
  final int maxLines;

  const _DirectInfoRow({
    required this.icon,
    required this.tone,
    required this.label,
    required this.value,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final c = nexusToneColors(tone, p);
    return Row(
      children: [
        NexusIconTile(
          icon: icon,
          background: c.bg,
          foreground: c.fg,
          size: 34,
          radius: 11,
          iconSize: 17,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: NexusText.cap(p)),
              Text(
                value,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: NexusText.strong(p),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One quick action under the group header: icon over label, 56 px tall.
class _QuickAction extends StatelessWidget {
  const _QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: GlassSurface(
        padding: EdgeInsets.zero,
        shadow: false,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(NexusRadius.lg),
            onTap: busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  busy
                      ? Center(
                          child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: p.accent),
                        ))
                      : Icon(icon, size: 22, color: p.accent),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: NexusText.small(p).copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w600,
                    ),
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

/// "Edit group": name and description, Save. Stays open (with the error in
/// a snackbar) if saving fails, closes when it succeeds.
class _EditGroupSheet extends StatefulWidget {
  const _EditGroupSheet({
    required this.initialTitle,
    required this.initialDescription,
    required this.onSave,
  });

  final String initialTitle;
  final String initialDescription;
  final Future<bool> Function(String title, String description) onSave;

  @override
  State<_EditGroupSheet> createState() => _EditGroupSheetState();
}

class _EditGroupSheetState extends State<_EditGroupSheet> {
  late final TextEditingController _title =
      TextEditingController(text: widget.initialTitle);
  late final TextEditingController _description =
      TextEditingController(text: widget.initialDescription);
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _title.addListener(_changed);
    _description.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _title.text.trim() != widget.initialTitle.trim() ||
      _description.text.trim() != widget.initialDescription.trim();

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await widget.onSave(_title.text, _description.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: NexusSheetPanel(
        heightFactor: .9,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NexusSheetHeader(
                title: context.l10n.editGroup,
                onClose: _saving ? null : () => Navigator.maybePop(context),
              ),
              const SizedBox(height: 14),
              NexusField(
                label: context.l10n.groupNameLabel,
                child: NexusInput(
                  key: const ValueKey('edit-group-name'),
                  controller: _title,
                  enabled: !_saving,
                ),
              ),
              const SizedBox(height: 12),
              NexusField(
                label: context.l10n.description,
                child: NexusArea(
                  controller: _description,
                  enabled: !_saving,
                  minLines: 2,
                  maxLines: 4,
                ),
              ),
              const SizedBox(height: 16),
              NexusButton(
                key: const ValueKey('edit-group-save'),
                label: context.l10n.save,
                leadingIcon: Icons.check_rounded,
                loading: _saving,
                onPressed: _saving || !_dirty || _title.text.trim().isEmpty
                    ? null
                    : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SharedItemPreview {
  final ConversationMediaTab tab;
  final String label;
  final bool isVideo;
  final Future<Uint8List?>? thumbnail;

  const _SharedItemPreview({
    required this.tab,
    required this.label,
    required this.isVideo,
    this.thumbnail,
  });
}

class _MediaLinksDocsSection extends StatelessWidget {
  final int count;
  final bool onlyStickers;
  final List<_SharedItemPreview> previews;
  final ValueChanged<ConversationMediaTab> onTap;

  const _MediaLinksDocsSection({
    required this.count,
    required this.onlyStickers,
    required this.previews,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return GlassSurface(
      radius: 24,
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Material(
            type: MaterialType.transparency,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              onTap: () => onTap(previews.first.tab),
              title: Text(
                onlyStickers ? context.l10n.sharedStickers : context.l10n.mediaLinksAndDocs,
                style: NexusText.strong(p),
              ),
              trailing: NexusToneChip(label: '$count', tone: NexusTone.maroon),
            ),
          ),
          // Same height for all three: a photo fills the space a file or
          // link uses for its name.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final preview in previews)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _tile(context, preview),
                    ),
                  ),
                for (var i = previews.length; i < 3; i++) const Spacer(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, _SharedItemPreview preview) {
    final p = NexusScope.of(context);
    final icon = switch (preview.tab) {
      ConversationMediaTab.docs => Icons.description_outlined,
      ConversationMediaTab.links => Icons.link_rounded,
      ConversationMediaTab.media =>
        preview.isVideo ? Icons.play_circle_outline : Icons.image_outlined,
    };
    final fallback = Center(child: Icon(icon, color: p.accent));
    final picture = preview.thumbnail == null
                  ? fallback
                  : FutureBuilder<Uint8List?>(
                      future: preview.thumbnail,
                      builder: (context, snapshot) {
                        final image = snapshot.data;
                        if (image == null) return fallback;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(
                              image,
                              cacheWidth: 360,
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                              errorBuilder: (_, _, _) => fallback,
                            ),
                            if (preview.isVideo)
                              const Center(
                                child: Icon(
                                  Icons.play_circle_fill,
                                  color: Colors.white,
                                  shadows: [Shadow(blurRadius: 5)],
                                ),
                              ),
                          ],
                        );
                      },
                    );
    return Material(
      color: Color.alphaBlend(p.glassTop, p.ground),
      borderRadius: BorderRadius.circular(NexusRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onTap(preview.tab),
        child: preview.label.isEmpty
            ? Semantics(
                button: true,
                label: preview.isVideo
                    ? context.l10n.video
                    : context.l10n.previewPhoto,
                child: Stack(
                  children: [
                    const AspectRatio(aspectRatio: 1.25),
                    Positioned.fill(child: picture),
                  ],
                ),
              )
            : Column(
                children: [
                  AspectRatio(aspectRatio: 1.25, child: picture),
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: ContentText(
                      fileNameForDisplay(preview.label),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NexusText.cap(p),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Members: you first, then admins, then everyone by name; a search box
/// when the group is long. Tap a person for what you can do with them;
/// the chat icon messages them directly.
class _MembersSection extends StatefulWidget {
  final List<ChatMember> members;
  final Map<String, Uint8List> photos;
  final ValueChanged<ChatMember> onOpenMember;
  final ValueChanged<ChatMember> onMessageMember;

  const _MembersSection({
    required this.members,
    required this.photos,
    required this.onOpenMember,
    required this.onMessageMember,
  });

  static const int searchFrom = 9;

  @override
  State<_MembersSection> createState() => _MembersSectionState();
}

class _MembersSectionState extends State<_MembersSection> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static int _rank(ChatMember m) => m.isMe
      ? 0
      : switch (m.role) {
          ConversationRole.owner => 1,
          ConversationRole.admin => 2,
          _ => 3,
        };

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final q = _query.trim().toLowerCase();
    final sorted = [...widget.members]..sort((a, b) {
        final r = _rank(a) - _rank(b);
        if (r != 0) return r;
        return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
      });
    final shown = q.isEmpty
        ? sorted
        : sorted
            .where((m) =>
                m.displayName.toLowerCase().contains(q) ||
                m.username.toLowerCase().contains(q))
            .toList();

    final rows = <Widget>[
      for (final m in shown)
        _MemberTile(
          key: ValueKey('member-${m.userId}'),
          member: m,
          photo: widget.photos[m.userId],
          onTap: m.isMe ? null : () => widget.onOpenMember(m),
          onMessage: m.isMe ? null : () => widget.onMessageMember(m),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        NexusSectionHeader(
          title: '${context.l10n.members} · ${widget.members.length}',
        ),
        const SizedBox(height: 8),
        if (widget.members.length >= _MembersSection.searchFrom) ...[
          NexusSearchField(
            controller: _search,
            hint: context.l10n.searchInMembers,
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 10),
        ],
        GlassSurface(
          padding: EdgeInsets.zero,
          shadow: false,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(NexusRadius.lg),
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, indent: 66, color: p.glassBorder),
                  rows[i],
                ],
                if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(context.l10n.noMembersMatch(_query.trim()),
                        style: NexusText.small(p)),
                  ),
              ],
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
  final VoidCallback? onTap;
  final VoidCallback? onMessage;

  const _MemberTile({
    super.key,
    required this.member,
    required this.photo,
    required this.onTap,
    required this.onMessage,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final name = member.displayName.trim().isEmpty
        ? (member.username.trim().isEmpty ? context.l10n.member : member.username)
        : member.displayName;
    final handle = member.username.trim().isEmpty
        ? ''
        : (member.username.startsWith('@')
            ? member.username
            : '@${member.username}');

    return Semantics(
      button: onTap != null,
      hint: onTap == null ? null : context.l10n.memberActionsFor(name),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
            child: Row(
              children: [
                NexusPersonAvatar(
                  initials: nexusInitials(name),
                  tone: member.isMe
                      ? NexusTone.maroon
                      : nexusToneFor(member.userId),
                  size: 42,
                  image: photo != null && photo!.isNotEmpty
                      ? Image.memory(photo!, fit: BoxFit.cover)
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: ContentText(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.strong(p),
                            ),
                          ),
                          if (member.isMe) ...[
                            const SizedBox(width: 6),
                            NexusToneChip(
                              label: context.l10n.you,
                              tone: NexusTone.neutral,
                              small: true,
                            ),
                          ],
                        ],
                      ),
                      if (handle.isNotEmpty)
                        ContentText(
                          handle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.cap(p),
                        ),
                    ],
                  ),
                ),
                // Only roles that mean something are labelled; "Member" is
                // everyone else.
                if (member.role.isAdminLike) ...[
                  const SizedBox(width: 8),
                  NexusToneChip(
                    label: member.role.labelIn(context.l10n),
                    tone: member.role == ConversationRole.owner
                        ? NexusTone.solid
                        : NexusTone.maroon,
                    small: true,
                  ),
                ],
                if (onMessage != null)
                  IconButton(
                    tooltip: context.l10n.messagePerson(name),
                    onPressed: onMessage,
                    icon: Icon(Icons.chat_bubble_outline_rounded,
                        size: 20, color: p.accent),
                  )
                else
                  const SizedBox(width: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DangerZoneSection extends StatelessWidget {
  final bool isGroup;
  final bool isDeleting;
  final VoidCallback onDelete;

  const _DangerZoneSection({
    required this.isGroup,
    required this.isDeleting,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final danger = p.isDark ? p.dangerInk : p.danger;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.isDark
            ? const Color(0x33E5484D)
            : const Color(0xFFFBE1E7).withValues(alpha: .75),
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        border: Border.all(color: const Color(0xFFB3261E).withValues(alpha: .25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: danger, size: 20),
              const SizedBox(width: 8),
              Text(
                context.l10n.dangerZone,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isGroup
                ? context.l10n.deletingRemovesThisConversationAndIts
                : context.l10n.deleteThisDirectConversationForBoth,
            style: NexusText.small(p).copyWith(
              color: p.isDark ? const Color(0xFFF4EEF1) : const Color(0xFF4A0D18),
            ),
          ),
          const SizedBox(height: 12),
          NexusButton(
            label: isDeleting ? context.l10n.chatDeleting : context.l10n.deleteConversation2,
            leadingIcon: Icons.delete_outline_rounded,
            tone: NexusButtonTone.danger,
            loading: isDeleting,
            onPressed: isDeleting ? null : onDelete,
          ),
        ],
      ),
    );
  }
}
