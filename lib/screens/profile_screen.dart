import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/avatar_service.dart';
import '../services/user_service.dart';
import 'edit_profile_screen.dart';
import 'login_screen.dart';
import 'privacy_settings_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  // ============================================================
  // SERVICE
  // ============================================================

  final UserService _userService = UserService();
  final AuthService _authService = AuthService();
  final AvatarService _avatarService = AvatarService();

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
  // profileImageId on the user is an asset_id, not a URL.
  // We resolve it to a signed MinIO download URL and then
  // fetch the bytes through AvatarService.downloadAssetBytes()
  // so the TCP connection is redirected to 10.0.2.2 while the
  // signed Host (minio-service) is left untouched.
  //
  // Image.network is never used: Flutter's default HttpClient
  // would try to DNS-resolve minio-service from the emulator
  // and fail, which is why the placeholder icon was showing
  // even after a successful 200 from the backend.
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
    _avatarService.dispose();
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
        _avatarBytes = null;
      });

      final assetId = user.profileImageId.trim();

      if (assetId.isNotEmpty) {
        _loadAvatarBytes(assetId);
      }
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

  Future<void> _loadAvatarBytes(String assetId) async {
    setState(() {
      _isResolvingAvatar = true;
    });

    try {
      final info = await _avatarService.getDownloadUrl(assetId);

      if (info.downloadUrl.isEmpty) {
        if (!mounted) return;

        setState(() {
          _avatarBytes = null;
        });
        return;
      }

      final bytes = await _avatarService.downloadAssetBytes(
        info.downloadUrl,
      );

      if (!mounted) return;

      setState(() {
        _avatarBytes = bytes;
      });
    } on AvatarServiceException {
      if (!mounted) return;

      setState(() {
        _avatarBytes = null;
      });
    } catch (e) {
      debugPrint('AVATAR LOAD ERROR: $e');

      if (!mounted) return;

      setState(() {
        _avatarBytes = null;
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

  String _cleanErrorMessage(Object error) {
    final message = error.toString();

    if (message.startsWith('Exception: ')) {
      return message.substring('Exception: '.length);
    }

    return message;
  }

  // ============================================================
  // LOGOUT
  // ============================================================

  Future<void> _onLogout() async {
    if (_isLoggingOut) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log Out'),
        content: const Text('Are you sure you want to log out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Log Out',
              style: TextStyle(color: Color(0xFF7D0418)),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isLoggingOut = true;
    });

    try {
      await _authService.logout();

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const LoginScreen()),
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
  // PROFILE IMAGE
  // ============================================================

  Widget _buildProfileImage() {
    if (_avatarBytes != null) {
      return ClipOval(
        child: Image.memory(
          _avatarBytes!,
          width: 110,
          height: 110,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return const Icon(
              Icons.person_rounded,
              size: 58,
              color: Color(0xFF838786),
            );
          },
        ),
      );
    }

    if (_isResolvingAvatar) {
      return const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Color(0xFF7D0418),
          ),
        ),
      );
    }

    return const Icon(
      Icons.person_rounded,
      size: 58,
      color: Color(0xFF838786),
    );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        leading: IconButton(
          onPressed: () {
            Navigator.pop(context);
          },
          icon: const Icon(
            Icons.arrow_back_rounded,
            color: Color(0xFF1A1C1E),
          ),
        ),
        title: const Text(
          'Profile',
          style: TextStyle(
            color: Color(0xFF1A1C1E),
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
      ),
      body: _buildBody(),
    );
  }

  // ============================================================
  // BODY
  // ============================================================

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
          color: Color(0xFF7D0418),
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 52,
                color: Color(0xFF7D0418),
              ),
              const SizedBox(height: 16),
              const Text(
                'Could not load your profile',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1A1C1E),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  color: Color(0xFF556066),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _loadProfile,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7D0418),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 13,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Retry',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: const Color(0xFF7D0418),
      onRefresh: _loadProfile,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        child: Column(
          children: [
            _buildProfileHeader(),
            const SizedBox(height: 18),
            _buildStats(),
            const SizedBox(height: 18),
            _buildSettings(),
            const SizedBox(height: 18),
            _buildLogoutButton(),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // PROFILE HEADER
  // ============================================================

  Widget _buildProfileHeader() {
    final username = _user?.username.trim() ?? '';

    final displayUsername = username.isEmpty
        ? '@username'
        : username.startsWith('@')
            ? username
            : '@$username';

    final displayName = _user?.displayName.trim() ?? '';
    final bio = _user?.bio.trim() ?? '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      decoration: BoxDecoration(
        color: const Color(0xFFF0EEF1),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Container(
            width: 110,
            height: 110,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFFE2E0E4),
              border: Border.all(
                color: Colors.white,
                width: 4,
              ),
            ),
            child: _buildProfileImage(),
          ),
          const SizedBox(height: 20),
          Text(
            displayName.isEmpty ? 'New User' : displayName,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1A1C1E),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            displayUsername,
            style: const TextStyle(
              fontSize: 15,
              color: Color(0xFF7D0418),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            bio.isEmpty ? 'No bio yet.' : bio,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              height: 1.5,
              color: Color(0xFF556066),
            ),
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: 165,
            child: OutlinedButton(
              onPressed: () async {
                final updated = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const EditProfileScreen(),
                  ),
                );

                if (!mounted) return;

                if (updated == true) {
                  await _loadProfile();
                }
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF7D0418),
                side: const BorderSide(color: Color(0xFF7D0418)),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text(
                'Edit Profile',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // STATS
  // ============================================================

  Widget _buildStats() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF0EEF1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          _buildStat(
            value: _formatNumber(_user?.friendsCount ?? 0),
            label: 'Friends',
          ),
          _buildStat(
            value: _formatNumber(_user?.followersCount ?? 0),
            label: 'Followers',
          ),
          _buildStat(
            value: _formatNumber(_user?.followingCount ?? 0),
            label: 'Following',
          ),
          _buildStat(
            value: _formatNumber(_user?.postsCount ?? 0),
            label: 'Posts',
          ),
        ],
      ),
    );
  }

  // ============================================================
  // SETTINGS
  // ============================================================

  Widget _buildSettings() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFF0EEF1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          _buildProfileOption(
            icon: Icons.shield_outlined,
            title: 'Privacy & Visibility',
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const PrivacySettingsScreen(),
                ),
              );

              if (!mounted) return;

              await _loadProfile();
            },
          ),
        ],
      ),
    );
  }

  // ============================================================
  // LOGOUT BUTTON
  // ============================================================

  Widget _buildLogoutButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _isLoggingOut ? null : _onLogout,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFFB42335),
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: _isLoggingOut
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.logout_rounded, size: 18),
                  SizedBox(width: 8),
                  Text(
                    'Log Out',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
      ),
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

  Widget _buildStat({
    required String value,
    required String label,
  }) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w500,
              color: Color(0xFF1A1C1E),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF556066),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // PROFILE OPTION
  // ============================================================

  Widget _buildProfileOption({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFDCE8EF),
              ),
              child: Icon(
                icon,
                color: const Color(0xFF556B7A),
                size: 22,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF1A1C1E),
                ),
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: Color(0xFF556066),
              size: 23,
            ),
          ],
        ),
      ),
    );
  }
}