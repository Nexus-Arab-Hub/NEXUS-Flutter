import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../screens/profile_screen.dart';
import '../services/user_avatar_cache.dart';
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
    try {
      // Fresh profile, so a changed or removed photo shows at once; the
      // bytes come from the shared cache (memory / disk / one download).
      final user = await users.getCurrentUser();
      photo.value = await UserAvatarCache.instance
          .photoForKnownId(user.id, user.profileImageId);
      _loaded = true;
    } catch (_) {
      // Offline or the server is down: show the last cached photo.
      try {
        final userId = await users.getCurrentUserId();
        photo.value = userId == null
            ? null
            : await UserAvatarCache.instance.photoFor(userId);
      } catch (_) {
        photo.value = null;
      }
      _loaded = true;
    } finally {
      _loading = false;
      users.dispose();
    }
  }

  static Future<void> reload() => ensureLoaded(force: true);
}

/// App-bar avatar: signed-in user's photo, or default profile icon.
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
            child: (bytes != null && bytes.isNotEmpty)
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
    return ColoredBox(
      color: const Color(0xFFD8E4EB),
      child: Center(
        child: Icon(
          Icons.person_rounded,
          size: widget.radius + 2,
          color: const Color(0xFF556066),
        ),
      ),
    );
  }
}
