import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/user_avatar_cache.dart';
import '../services/user_service.dart';
import '../widgets/chat_theme.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'edit_profile_screen.dart';
import 'login_screen.dart';
import 'media_auto_download_screen.dart';
import 'privacy_settings_screen.dart';
import '../utils/user_messages.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';
import '../services/push_notification_service.dart';
import '../widgets/message_previews_row.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.userService});

  /// Injected in tests; defaults to the real service.
  final UserService? userService;

  /// Friends / Followers / Following / Posts aren't implemented yet, so the
  /// stats row is hidden (with its spacing). Set to true once they are.
  static const bool showSocialStats = false;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  // ============================================================
  // SERVICE
  // ============================================================

  late final UserService _userService = widget.userService ?? UserService();
  final AuthService _authService = AuthService();

  // ============================================================
  // STATE
  // ============================================================

  bool _isLoading = true;
  String? _errorMessage;
  UserProfile? _user;
  bool _isLoggingOut = false;

  // ------------------------------------------------------------
  // AVATAR STATE
  //
  // profileImageId on the user is an asset_id, not a URL. The
  // bytes come from the shared UserAvatarCache (memory, disk,
  // then one download through the MinIO-aware transport), the
  // same photo every other screen shows for this user.
  //
  // Image.network is never used: Flutter's default HttpClient
  // would try to DNS-resolve minio-service from the emulator.
  // ------------------------------------------------------------

  Uint8List? _avatarBytes;
  bool _isResolvingAvatar = false;

  // ============================================================
  // INIT
  // ============================================================

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  @override
  void dispose() {
    _userService.dispose();
    _authService.dispose();
    super.dispose();
  }

  // ============================================================
  // LOAD PROFILE
  // ============================================================

  Future<void> _loadProfile() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final user = await _userService.getCurrentUser();

      if (!mounted) return;

      setState(() {
        _user = user;
        _isLoading = false;
        _errorMessage = null;
        // Keep the photo on screen while refreshing; show a cached one
        // immediately on first open.
        _avatarBytes ??= UserAvatarCache.instance.cachedPhotoFor(user.id);
      });

      _loadAvatarBytes(user.id, user.profileImageId.trim());
    } catch (e) {
      debugPrint('PROFILE ERROR: $e');

      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _errorMessage = _cleanErrorMessage(e);
      });
    }
  }

  // ============================================================
  // LOAD AVATAR BYTES
  // ============================================================

  Future<void> _loadAvatarBytes(String userId, String assetId) async {
    // A spinner only when there is nothing to show yet.
    if (_avatarBytes == null && assetId.isNotEmpty) {
      setState(() {
        _isResolvingAvatar = true;
      });
    }

    try {
      final bytes = await UserAvatarCache.instance.photoForKnownId(
        userId,
        assetId,
      );

      if (!mounted) return;

      setState(() {
        // An unavailable photo keeps the one already shown; a removed
        // photo (no asset id) clears it.
        if (bytes != null || assetId.isEmpty) _avatarBytes = bytes;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isResolvingAvatar = false;
        });
      }
    }
  }

  // ============================================================
  // CLEAN ERROR MESSAGE
  // ============================================================

  String _cleanErrorMessage(Object error) => userMessageFor(error);

  // ============================================================
  // LOGOUT
  // ============================================================

  Future<void> _onLogout() async {
    if (_isLoggingOut) return;

    final confirmed = await showNexusConfirmDialog(
      context,
      title: context.l10n.logOut,
      message: context.l10n.areYouSureYouWantTo,
      confirmLabel: context.l10n.logOut,
      icon: Icons.logout_rounded,
      danger: true,
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isLoggingOut = true;
    });

    try {
      await _authService.logout();

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        nexusEnterAppRoute((context) => const LoginScreen()),
        (route) => false,
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoggingOut = false;
        });
      }
    }
  }

  // ============================================================
  // EDIT PROFILE / PRIVACY (same navigation and reload as before)
  // ============================================================

  Future<void> _openEditProfile() async {
    final updated = await Navigator.push<bool>(
      context,
      nexusPushRoute((context) => const EditProfileScreen()),
    );

    if (!mounted) return;

    if (updated == true) {
      await _loadProfile();
    }
  }

  Future<void> _openPrivacy() async {
    await Navigator.push(
      context,
      nexusPushRoute((context) => const PrivacySettingsScreen()),
    );

    if (!mounted) return;

    await _loadProfile();
  }

  // ============================================================
  // PROFILE IMAGE
  // ============================================================

  Widget _buildProfileImage(NexusPalette p) {
    final placeholder = ColoredBox(
      color: p.soft,
      child: Center(
        child: Icon(Icons.person_rounded, size: 52, color: p.softInk),
      ),
    );

    if (_avatarBytes != null) {
      return Image.memory(
        _avatarBytes!,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => placeholder,
      );
    }

    if (_isResolvingAvatar) {
      return ColoredBox(
        color: p.soft,
        child: Center(
          child: SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 2, color: p.primary),
          ),
        ),
      );
    }

    return placeholder;
  }

  // ============================================================
  // BUILD
  // ============================================================

  double _headerHeight = 68;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: Builder(
          builder: (context) {
            return Stack(
              fit: StackFit.expand,
              children: [
                SafeArea(top: false, child: _buildBody(context)),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: _headerHeight + 14,
                  child: const NexusEdgeFade(alignment: Alignment.topCenter),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: NexusChromeSize(
                    onHeightChanged: (height) {
                      if (_headerHeight != height) {
                        setState(() => _headerHeight = height);
                      }
                    },
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                        child: _buildTopBar(context),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final p = NexusScope.of(context);
    return Row(
      children: [
        NexusFloatingSurface(
          glass: true,
          child: IconButton(
            style: IconButton.styleFrom(minimumSize: const Size.square(48)),
            tooltip: context.l10n.back,
            onPressed: () => Navigator.maybePop(context),
            icon: const BackButtonIcon(),
          ),
        ),
        const SizedBox(width: 12),
        // Appearance lives in the settings list below (one place for it).
        Expanded(child: Text(context.l10n.profile, style: NexusText.title(p))),
      ],
    );
  }

  // ============================================================
  // BODY
  // ============================================================

  Widget _buildBody(BuildContext context) {
    final p = NexusScope.of(context);

    if (_isLoading) {
      // Same shape as the page that is coming: header card, then rows.
      return SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, _headerHeight + 12, 20, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: const Column(
              children: [
                NexusListSkeleton(count: 1, rowHeight: 112),
                SizedBox(height: 10),
                NexusListSkeleton(count: 4, rowHeight: 60, avatar: false),
              ],
            ),
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: RiseIn(
            child: GlassSurface(
              sheen: true,
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NexusIconTile(
                    icon: Icons.error_outline_rounded,
                    background: p.soft,
                    foreground: p.softInk,
                    size: 56,
                    radius: 18,
                    iconSize: 26,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    context.l10n.couldNotLoadYourProfile,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: NexusText.body(p).copyWith(fontSize: 13),
                  ),
                  const SizedBox(height: 18),
                  NexusButton(
                    label: context.l10n.retry,
                    leadingIcon: Icons.refresh_rounded,
                    compact: true,
                    onPressed: _loadProfile,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: p.primary,
      onRefresh: _loadProfile,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, _headerHeight + 12, 20, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RiseIn(child: _buildProfileHeader(p)),
                const SizedBox(height: 22),
                if (ProfileScreen.showSocialStats) ...[
                  RiseIn(
                    delay: const Duration(milliseconds: 100),
                    child: _buildStats(p),
                  ),
                  const SizedBox(height: 18),
                ],
                RiseIn(
                  delay: const Duration(milliseconds: 160),
                  child: _buildSettings(),
                ),
                const SizedBox(height: 10),
                RiseIn(
                  delay: const Duration(milliseconds: 220),
                  child: _buildLogoutButton(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // PROFILE HEADER
  // ============================================================

  Widget _buildProfileHeader(NexusPalette p) {
    final username = _user?.username.trim() ?? '';

    final displayUsername = username.isEmpty
        ? '@username'
        : username.startsWith('@')
        ? username
        : '@$username';

    final displayName = _user?.displayName.trim() ?? '';
    final bio = _user?.bio.trim() ?? '';

    return Column(
      children: [
        NexusAvatarRing(size: 116, ringWidth: 4, child: _buildProfileImage(p)),
        const SizedBox(height: 16),
        Text(
          displayName.isEmpty ? context.l10n.newUser : displayName,
          textAlign: TextAlign.center,
          style: AppTypography.asSerif(
            TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.56,
              height: 1.15,
              color: p.ink,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: p.soft,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            displayUsername,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: p.softInk,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            bio.isEmpty ? context.l10n.noBioYet : bio,
            textAlign: TextAlign.center,
            style: NexusText.body(p),
          ),
        ),
        const SizedBox(height: 18),
        NexusButton(
          label: context.l10n.editProfile,
          leadingIcon: Icons.edit_outlined,
          compact: true,
          onPressed: _openEditProfile,
        ),
      ],
    );
  }

  // ============================================================
  // STATS
  // ============================================================

  Widget _buildStats(NexusPalette p) {
    return GlassSurface(
      radius: 24,
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 6),
      sheen: true,
      sheenDelay: const Duration(milliseconds: 1200),
      interactive: true,
      child: Row(
        children: [
          _buildStat(
            p,
            value: _user?.friendsCount ?? 0,
            label: context.l10n.friends,
          ),
          _statDivider(p),
          _buildStat(
            p,
            value: _user?.followersCount ?? 0,
            label: context.l10n.followers,
          ),
          _statDivider(p),
          _buildStat(
            p,
            value: _user?.followingCount ?? 0,
            label: context.l10n.following,
          ),
          _statDivider(p),
          _buildStat(
            p,
            value: _user?.postsCount ?? 0,
            label: context.l10n.posts,
          ),
        ],
      ),
    );
  }

  Widget _statDivider(NexusPalette p) => Container(
    width: 1,
    height: 30,
    color: p.isDark
        ? Colors.white.withValues(alpha: .1)
        : const Color(0xFF1B1D22).withValues(alpha: .08),
  );

  // ============================================================
  // SETTINGS
  // ============================================================

  Widget _buildSettings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const NexusDarkModeRow(),
        const SizedBox(height: 10),
        const ChatThemePicker(),
        const SizedBox(height: 10),
        // Arabic (right-to-left) or English; follows the phone by default.
        ValueListenableBuilder<Locale?>(
          valueListenable: AppLocaleController.locale,
          builder: (context, locale, _) => NexusActionRow(
            icon: Icons.translate_rounded,
            title: context.l10n.language,
            subtitle: switch (locale?.languageCode) {
              'ar' => context.l10n.languageArabic,
              'en' => context.l10n.languageEnglish,
              _ => context.l10n.languageSystem,
            },
            onTap: _chooseLanguage,
          ),
        ),
        // Closed-app push copy; Android only, and only once the gateway
        // accepts the field (see messagePreviewsSupported).
        if (PushNotificationService.messagePreviewsSupported &&
            PushNotificationService.instance.isAvailable) ...[
          const SizedBox(height: 10),
          const MessagePreviewsRow(),
        ],
        const SizedBox(height: 10),
        NexusActionRow(
          icon: Icons.download_for_offline_outlined,
          title: context.l10n.mediaAutoDownload,
          subtitle: context.l10n.mediaAutoDownloadSubtitle,
          onTap: () => Navigator.push(
            context,
            nexusPushRoute((context) => const MediaAutoDownloadScreen()),
          ),
        ),
        const SizedBox(height: 10),
        NexusActionRow(
          icon: Icons.shield_outlined,
          title: context.l10n.privacyVisibility,
          subtitle: context.l10n.privacySubtitle,
          onTap: _openPrivacy,
        ),
      ],
    );
  }

  Future<void> _chooseLanguage() async {
    final l10n = context.l10n;
    final choice = await showNexusActionSheet<String>(
      context,
      title: l10n.language,
      actions: [
        NexusSheetAction(
          value: 'system',
          icon: Icons.phone_android_rounded,
          label: l10n.languageSystem,
          caption: l10n.languageSystemCaption,
          tone: NexusTone.neutral,
        ),
        NexusSheetAction(
          value: 'en',
          icon: Icons.translate_rounded,
          label: l10n.languageEnglish,
          tone: NexusTone.blue,
        ),
        NexusSheetAction(
          value: 'ar',
          icon: Icons.translate_rounded,
          label: l10n.languageArabic,
          tone: NexusTone.maroon,
        ),
      ],
    );
    if (choice == null) return;
    await AppLocaleController.set(choice == 'system' ? null : Locale(choice));
  }

  // ============================================================
  // LOGOUT BUTTON
  // ============================================================

  Widget _buildLogoutButton() {
    return NexusActionRow(
      icon: Icons.logout_rounded,
      title: context.l10n.logOut2,
      subtitle: context.l10n.youCanSignBackInAny,
      danger: true,
      loading: _isLoggingOut,
      onTap: _isLoggingOut ? null : _onLogout,
      trailing: const SizedBox.shrink(),
    );
  }

  // ============================================================
  // FORMAT NUMBER
  // ============================================================

  String _formatNumber(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    }

    if (value >= 1000) {
      final formatted = value / 1000;

      if (formatted >= 10) {
        return '${formatted.toStringAsFixed(0)}k';
      }

      return '${formatted.toStringAsFixed(1)}k';
    }

    return value.toString();
  }

  // ============================================================
  // STAT WIDGET
  // ============================================================

  Widget _buildStat(
    NexusPalette p, {
    required int value,
    required String label,
  }) {
    return Expanded(
      child: Column(
        children: [
          CountUpText(
            value: value,
            format: _formatNumber,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(label, style: NexusText.cap(p)),
        ],
      ),
    );
  }
}
