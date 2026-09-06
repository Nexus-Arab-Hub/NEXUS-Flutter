import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../screens/profile_screen.dart';
import '../services/avatar_service.dart';
import '../services/user_service.dart';

/// Shared in-memory photo for every app-bar avatar.
class CurrentUserAvatarStore {
  static final ValueNotifier<Uint8List?> photo = ValueNotifier(null);
  static bool _loading = false;
  static bool _loaded = false;

  static Future<void> ensureLoaded({bool force = false}) async {
    if (_loading) return;
    if (_loaded && !force) return;
    _loading = true;

    final users = UserService();
    final avatars = AvatarService();
    try {
      final user = await users.getCurrentUser();
      final assetId = user.profileImageId.trim();
      if (assetId.isEmpty) {
        photo.value = null;
        _loaded = true;
        return;
      }

      final info = await avatars.getDownloadUrl(assetId);
      if (info.downloadUrl.isEmpty) {
        photo.value = null;
        _loaded = true;
        return;
      }

      photo.value = await avatars.downloadAssetBytes(info.downloadUrl);
      _loaded = true;
    } catch (_) {
      photo.value = null;
      _loaded = true;
    } finally {
      _loading = false;
      users.dispose();
      avatars.dispose();
    }
  }

  static Future<void> reload() => ensureLoaded(force: true);
}

/// App-bar avatar: signed-in user's photo, or `assets/images/avatar.jpg`.
class CurrentUserAvatar extends StatefulWidget {
  final double radius;
  final bool openProfile;

  const CurrentUserAvatar({
    super.key,
    this.radius = 16,
    this.openProfile = true,
  });

  @override
  State<CurrentUserAvatar> createState() => _CurrentUserAvatarState();
}

class _CurrentUserAvatarState extends State<CurrentUserAvatar> {
  @override
  void initState() {
    super.initState();
    CurrentUserAvatarStore.ensureLoaded();
    CurrentUserAvatarStore.photo.addListener(_onChange);
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    CurrentUserAvatarStore.photo.removeListener(_onChange);
    super.dispose();
  }

  Future<void> _openProfile() async {
    if (!widget.openProfile) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const ProfileScreen()),
    );
    await CurrentUserAvatarStore.reload();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = CurrentUserAvatarStore.photo.value;
    final size = widget.radius * 2;

    return ClipOval(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.openProfile ? _openProfile : null,
          child: SizedBox(
            width: size,
            height: size,
            child: bytes != null
                ? Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _defaultPhoto(size),
                  )
                : _defaultPhoto(size),
          ),
        ),
      ),
    );
  }

  Widget _defaultPhoto(double size) {
    return Image.asset(
      'assets/images/avatar.jpg',
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => ColoredBox(
        color: const Color(0xFFD8E4EB),
        child: Icon(
          Icons.person_rounded,
          size: widget.radius + 2,
          color: const Color(0xFF556066),
        ),
      ),
    );
  }
}
