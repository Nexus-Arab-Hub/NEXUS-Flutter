import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/chat_service.dart';
import '../services/user_avatar_cache.dart';
import '../services/user_service.dart';
import '../widgets/add_conversation_member_sheet.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'conversation_media_screen.dart';
import '../l10n/l10n.dart';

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
  bool _onlySharedStickers = false;
  List<_SharedItemPreview> _sharedItems = const [];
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
          e is ChatServiceException
              ? e.message
              : context.l10n.couldNotLoadConversationDetails,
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
        for (final item in index.stickers.take(3))
          (
            at: item.createdAt,
            tab: ConversationMediaTab.stickers,
            label: context.l10n.sticker,
            media: item,
          ),
      ]..sort((a, b) => b.at.compareTo(a.at));
      final previews = [
        for (final entry in entries.take(3))
          _SharedItemPreview(
            tab: entry.tab,
            label: entry.label.isNotEmpty ? entry.label : context.l10n.sharedMedia,
            isVideo: entry.media?.isVideo ?? false,
            thumbnail: entry.media == null
                ? null
                : loadConversationThumbnail(_service, entry.media!),
          ),
      ];
      setState(() {
        _mediaCount = index.count;
        _onlySharedStickers = index.count == index.stickers.length;
        _sharedItems = previews;
      });
    } catch (_) {}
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

  Future<void> _updateConversationInfo() async {
    if (!_canUpdateInfo) return;

    final title = _titleController.text.trim();

    if (title.isEmpty) {
      _showSnackBar(context.l10n.titleCannotBeEmpty);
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

      _showSnackBar(context.l10n.conversationInformationUpdated);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSavingInfo = false);
      _showSnackBar(
        e is ChatServiceException
            ? e.message
            : context.l10n.couldNotUpdateTheConversation,
      );
    }
  }

  /// Opens the search-and-select sheet and adds ONE person to the group.
  ///
  /// The id sent to the server is the `id` of the chosen search result;
  /// nothing is typed or constructed. Admin/owner-only (see [_canAddMembers]),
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

    final added = await showModalBottomSheet<ChatUserSummary>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(
        alpha: NexusScope.of(context).isDark ? .5 : .22,
      ),
      builder: (sheetContext) => AddConversationMemberSheet(
        search: _service.searchUsers,
        existingMemberIds: _members.map((member) => member.userId).toSet(),
        currentUserId: myUserId,
        onAdd: (user) => _service.addUsers(
          conversationId: _conversationId,
          userIds: [user.id],
        ),
      ),
    );

    // Dismissed, or the add failed (the sheet showed the error and stayed
    // open until the user closed it): membership is unchanged.
    if (added == null || !mounted) return;

    final refreshed = await _loadConversation();
    if (!mounted || !refreshed) {
      // The add itself succeeded; only the list refresh failed (and has
      // already shown its own error).
      return;
    }

    // The backend answers success even for an id it treats as already a
    // member, so confirm the person is really in the refreshed list.
    final name = added.displayName.trim().isNotEmpty
        ? added.displayName
        : added.username;
    final isMember = _members.any(
      (member) => member.userId.toLowerCase() == added.id.toLowerCase(),
    );
    _showSnackBar(
      isMember ? '$name added.' : 'The server did not add $name.',
    );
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

      _showSnackBar('${member.displayName} removed.');
    } catch (e) {
      _showSnackBar(
        e is ChatServiceException ? e.message : currentL10n().couldNotRemoveTheMember,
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

      _showSnackBar('${member.displayName} role changed to ${newRole.label}.');
    } catch (e) {
      _showSnackBar(
        e is ChatServiceException ? e.message : context.l10n.couldNotChangeTheRole,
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
        e is ChatServiceException
            ? e.message
            : context.l10n.couldNotDeleteTheConversation,
      );
    }
  }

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
                  if (_isGroup)
                    RiseIn(
                      delay: const Duration(milliseconds: 110),
                      child: _ConversationInformationSection(
                        titleController: _titleController,
                        descriptionController: _descriptionController,
                        canUpdate: _canUpdateInfo,
                        isSaving: _isSavingInfo,
                        onUpdate: _updateConversationInfo,
                      ),
                    )
                  else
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
                  if (_isGroup) ...[
                    const SizedBox(height: 18),
                    RiseIn(
                      delay: const Duration(milliseconds: 210),
                      child: _MembersSection(
                        isGroup: _isGroup,
                        currentUserRole: _currentUserRole,
                        members: _members,
                        photos: _photos,
                        canAddMembers: _canAddMembers,
                        canUpdateRoles: _canUpdateRoles,
                        canRemoveMember: _canRemoveMember,
                        onAddMember: _addMember,
                        onRemoveMember: _removeMember,
                        onChangeRole: _changeRole,
                      ),
                    ),
                  ],
                  if (_sharedItems.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    RiseIn(
                      delay: const Duration(milliseconds: 160),
                      child: _MediaLinksDocsSection(
                        count: _mediaCount,
                        onlyStickers: _onlySharedStickers,
                        previews: _sharedItems,
                        onTap: _openMediaDocs,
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
                  ] else if (!_isGroup) ...[
                    const SizedBox(height: 14),
                    Text(
                      context.l10n.noDirectConversationActionsAreAvailable,
                      textAlign: TextAlign.center,
                      style: NexusText.small(p),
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
    final photo = _isGroup ? null : _directOtherPhoto;
    final url = _isGroup ? _chat.avatarUrl.trim() : _directAvatarUrl;
    final colors = nexusToneColors(nexusToneFor(_chat.id), p);

    Widget face() {
      final fallback = Container(
        color: colors.bg,
        alignment: Alignment.center,
        child: _isGroup
            ? Icon(Icons.groups_rounded, size: 38, color: colors.fg)
            : Text(
                nexusInitials(name),
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: colors.fg,
                ),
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
        Text(
          name,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -.44,
            color: p.ink,
          ),
        ),
        if (!_isGroup && _directUsername.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(_directUsername, style: NexusText.small(p)),
        ],
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            NexusToneChip(
              label: _isGroup
                  ? context.l10n.membersCount(_members.length)
                  : context.l10n.directConversation,
              tone: NexusTone.neutral,
            ),
            NexusToneChip(
              label: context.l10n.currentRole(_currentUserRole.label),
              tone: _isAdminLike ? NexusTone.solid : NexusTone.maroon,
              icon: Icons.shield_outlined,
            ),
          ],
        ),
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
        value: shown(bio, 'No bio yet.'),
        maxLines: 3,
      ),
      _DirectInfoRow(
        icon: Icons.mail_outline_rounded,
        tone: NexusTone.blue,
        label: context.l10n.email,
        value: shown(email, 'Not shared'),
      ),
      if (showPhone)
        _DirectInfoRow(
          icon: Icons.phone_outlined,
          tone: NexusTone.mint,
          label: context.l10n.phone,
          value: shown(phoneNumber, 'Not shared'),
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

class _ConversationInformationSection extends StatelessWidget {
  final TextEditingController titleController;
  final TextEditingController descriptionController;
  final bool canUpdate;
  final bool isSaving;
  final VoidCallback onUpdate;

  const _ConversationInformationSection({
    required this.titleController,
    required this.descriptionController,
    required this.canUpdate,
    required this.isSaving,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return GlassSurface(
      radius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.l10n.conversationInformation,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 12),
          NexusField(
            label: context.l10n.title,
            child: NexusInput(
              controller: titleController,
              enabled: canUpdate,
            ),
          ),
          const SizedBox(height: 12),
          NexusField(
            label: context.l10n.description,
            child: NexusArea(
              controller: descriptionController,
              enabled: canUpdate,
              minLines: 2,
              maxLines: 4,
            ),
          ),
          if (canUpdate) ...[
            const SizedBox(height: 14),
            NexusButton(
              label: context.l10n.update,
              leadingIcon: Icons.save_outlined,
              loading: isSaving,
              onPressed: isSaving ? null : onUpdate,
            ),
          ],
        ],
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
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
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, _SharedItemPreview preview) {
    final p = NexusScope.of(context);
    final icon = switch (preview.tab) {
      ConversationMediaTab.docs => Icons.description_outlined,
      ConversationMediaTab.links => Icons.link_rounded,
      ConversationMediaTab.stickers => Icons.emoji_emotions_outlined,
      ConversationMediaTab.media =>
        preview.isVideo ? Icons.play_circle_outline : Icons.image_outlined,
    };
    final fallback = Center(child: Icon(icon, color: p.accent));
    return Material(
      color: Color.alphaBlend(p.glassTop, p.ground),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onTap(preview.tab),
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: 1.25,
              child: preview.thumbnail == null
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
                              fit: preview.tab == ConversationMediaTab.stickers
                                  ? BoxFit.contain
                                  : BoxFit.cover,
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
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(6),
              child: Text(
                preview.label,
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

class _MembersSection extends StatelessWidget {
  final bool isGroup;
  final ConversationRole currentUserRole;
  final List<ChatMember> members;
  final Map<String, Uint8List> photos;
  final bool canAddMembers;
  final bool canUpdateRoles;
  final bool Function(ChatMember member) canRemoveMember;
  final VoidCallback onAddMember;
  final ValueChanged<ChatMember> onRemoveMember;
  final void Function(ChatMember member, ConversationRole newRole) onChangeRole;

  const _MembersSection({
    required this.isGroup,
    required this.currentUserRole,
    required this.members,
    required this.photos,
    required this.canAddMembers,
    required this.canUpdateRoles,
    required this.canRemoveMember,
    required this.onAddMember,
    required this.onRemoveMember,
    required this.onChangeRole,
  });

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.members,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: p.ink,
                    ),
                  ),
                  Text(
                    '${members.length} participants',
                    style: NexusText.cap(p),
                  ),
                ],
              ),
            ),
            if (canAddMembers)
              NexusButton(
                key: const ValueKey('open-add-member'),
                label: context.l10n.addMember,
                leadingIcon: Icons.group_add_outlined,
                tone: NexusButtonTone.soft,
                compact: true,
                onPressed: onAddMember,
              ),
          ],
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < members.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _MemberTile(
            member: members[i],
            photo: photos[members[i].userId],
            canUpdateRole: canUpdateRoles &&
                ConversationRolePermissions.canChangeRole(
                  isGroup: isGroup,
                  actor: currentUserRole,
                  target: members[i],
                ),
            canRemove: canRemoveMember(members[i]),
            onRemove: () => onRemoveMember(members[i]),
            onChangeRole: (role) => onChangeRole(members[i], role),
          ),
        ],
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
    final p = NexusScope.of(context);
    final name = member.displayName.trim().isEmpty
        ? (member.username.trim().isEmpty ? context.l10n.member : member.username)
        : member.displayName;
    final handle = member.username.trim().isEmpty
        ? ''
        : (member.username.startsWith('@')
            ? member.username
            : '@${member.username}');
    final roleTone = switch (member.role) {
      ConversationRole.owner => NexusTone.solid,
      ConversationRole.admin => NexusTone.pink,
      _ => NexusTone.neutral,
    };

    final items = <NexusMenuItem<String>>[
      if (canUpdateRole) ...[
        // Backend roles are member|admin|owner only (no moderator).
        NexusMenuItem(
          value: 'admin',
          icon: Icons.shield_outlined,
          label: context.l10n.makeAdmin,
        ),
        NexusMenuItem(
          value: 'member',
          icon: Icons.person_outline_rounded,
          label: context.l10n.makeMember,
        ),
      ],
      if (canRemove)
        NexusMenuItem(
          value: 'remove',
          icon: Icons.person_remove_outlined,
          label: context.l10n.remove,
          danger: true,
        ),
    ];

    return GlassSurface(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Row(
        children: [
          NexusPersonAvatar(
            initials: nexusInitials(name),
            tone: member.isMe ? NexusTone.maroon : nexusToneFor(member.userId),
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
                      child: Text(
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
                  Text(
                    handle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NexusText.cap(p),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          NexusToneChip(label: member.role.label, tone: roleTone),
          if (items.isNotEmpty)
            NexusMenuButton<String>(
              tooltip: context.l10n.changeRoleOrRemove,
              items: items,
              onSelected: (value) {
                switch (value) {
                  case 'admin':
                    onChangeRole(ConversationRole.admin);
                  case 'member':
                    onChangeRole(ConversationRole.member);
                  case 'remove':
                    onRemove();
                }
              },
            )
          else
            const SizedBox(width: 8),
        ],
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
    final danger = p.isDark ? const Color(0xFFFFB4AB) : const Color(0xFFB3261E);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.isDark
            ? const Color(0x33E5484D)
            : const Color(0xFFFBE1E7).withValues(alpha: .75),
        borderRadius: BorderRadius.circular(24),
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
                  fontWeight: FontWeight.w800,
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
            label: isDeleting ? 'Deleting...' : context.l10n.deleteConversation2,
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
