import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../screens/profile_screen.dart';
import '../services/user_avatar_cache.dart';
import '../services/user_service.dart';
import '../l10n/l10n.dart';
import 'nexus_ui/nexus_ui.dart';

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
    CurrentUserProfileStore.profile.addListener(_onChange);
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    CurrentUserAvatarStore.photo.removeListener(_onChange);
    CurrentUserProfileStore.profile.removeListener(_onChange);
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
    // In headers (it opens Profile) it matches the bell beside it: the same
    // 48 dp circle and hairline (B4: it used to be a smaller borderless disc).
    final size = widget.openProfile && widget.radius * 2 < 48
        ? 48.0
        : widget.radius * 2;
    final ring = widget.openProfile
        ? NexusScope.of(context).glassBorder
        : null;

    // One accessible "Profile" button with its own bounds; the initials
    // text inside is not read out (it merged into the page's root node).
    // The tap is on the Semantics node too: excludeSemantics drops the
    // InkWell's own action, so it was read as plain text (N13). The hit
    // area is at least 48 dp; the photo keeps its size.
    final target = size < 48 ? 48.0 : size;
    return Semantics(
      container: true,
      button: widget.openProfile,
      label: context.l10n.profile,
      onTap: widget.openProfile ? _openProfile : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.openProfile ? _openProfile : null,
        child: SizedBox.square(
          dimension: target,
          child: Center(
            child: Container(
              foregroundDecoration: ring == null
                  ? null
                  : BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: ring),
                    ),
              child: ClipOval(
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
      ),
            ),
          ),
        ),
      ),
    );
  }

  /// No photo: the user's initials on their own tone, exactly as member
  /// lists show them ("AL" there, a generic person icon here before).
  /// The icon remains only until the profile is known.
  Widget _defaultPhoto(double size) {
    final profile = CurrentUserProfileStore.profile.value;
    if (profile != null) {
      final name = profile.displayName.trim().isNotEmpty
          ? profile.displayName
          : profile.username;
      final initials = nexusInitials(name);
      if (initials.trim().isNotEmpty) {
        // Maroon, like the "You" row in member lists.
        final c = nexusToneColors(NexusTone.maroon, NexusScope.of(context));
        return ColoredBox(
          color: c.bg,
          child: Center(
            child: Text(
              initials,
              maxLines: 1,
              style: TextStyle(
                fontSize: size * .31,
                fontWeight: FontWeight.w700,
                color: c.fg,
              ),
            ),
          ),
        );
      }
    }
    return ColoredBox(
      color: NexusScope.of(context).soft,
      child: Center(
        child: Icon(
          Icons.person_rounded,
          size: size / 2 + 2,
          color: NexusScope.of(context).softInk,
        ),
      ),
    );
  }
}
