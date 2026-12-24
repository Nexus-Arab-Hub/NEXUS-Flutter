import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/asset_ids.dart';
import '../services/auth_service.dart';
import '../services/avatar_service.dart';
import '../services/user_avatar_cache.dart';
import '../services/user_service.dart';
import '../widgets/image_framing.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../widgets/profile_photo_crop_screen.dart';
import 'delete_account_otp_screen.dart';
import '../l10n/l10n.dart';
import '../utils/user_messages.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({
    super.key,
    this.userService,
    this.authService,
    this.avatarService,
  });

  /// Optional services (tests); each defaults to a new real instance.
  final UserService? userService;
  final AuthService? authService;
  final AvatarService? avatarService;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  // ============================================================
  // SERVICE
  // ============================================================

  late final UserService _userService = widget.userService ?? UserService();
  late final AuthService _authService = widget.authService ?? AuthService();
  late final AvatarService _avatarService =
      widget.avatarService ?? AvatarService();
  final ImagePicker _imagePicker = ImagePicker();

  // ============================================================
  // CONTROLLERS
  // ============================================================

  final TextEditingController _displayNameController =
      TextEditingController();

  final TextEditingController _usernameController = TextEditingController();

  final TextEditingController _bioController = TextEditingController();

  final TextEditingController _birthDateController = TextEditingController();

  // ============================================================
  // STATE
  // ============================================================

  DateTime? _birthDate;

  // Keep track of the loaded user's contact info so we can
  // send it to DeleteAccount (which requires email/phone).
  String? _userEmail;
  String? _userPhone;

  // ------------------------------------------------------------
  // AVATAR STATE
  //
  // _profileImageId -> the asset_id currently linked to the
  //                    user (comes from GET /users/{id}).
  // _avatarBytes    -> the raw image bytes, from the shared
  //                    UserAvatarCache.
  //
  // We NEVER pass the backend's download URL to Image.network.
  // That URL is signed for the internal MinIO host
  // (minio-service:9000), which the Android emulator cannot
  // resolve. Image.network uses Flutter's default HttpClient,
  // so it would fail DNS lookup and fall back to the
  // placeholder. The cache downloads through the transport
  // that keeps the signed Host header but physically connects
  // to 10.0.2.2.
  // ------------------------------------------------------------

  String? _profileImageId;
  Uint8List? _avatarBytes;

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isDeleting = false;
  bool _isUploadingAvatar = false;
  bool _isResolvingAvatar = false;

  // True once a new photo has been linked to the profile. The photo is
  // saved immediately (not on "Save"), so leaving the screen by any route
  // must still tell the caller to refresh.
  bool _avatarChanged = false;

  // ============================================================
  // INIT
  // ============================================================

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  @override
  void dispose() {
    _displayNameController.dispose();
    _usernameController.dispose();
    _bioController.dispose();
    _birthDateController.dispose();

    _userService.dispose();
    _authService.dispose();
    _avatarService.dispose();

    super.dispose();
  }

  // ============================================================
  // LOAD CURRENT USER
  // ============================================================

  Future<void> _loadUser() async {
    try {
      final user = await _userService.getCurrentUser();

      if (!mounted) return;

      setState(() {
        _displayNameController.text = user.displayName;
        _usernameController.text = user.username;
        _bioController.text = user.bio;

        _birthDate = user.birthDate;

        _userEmail = user.email.isNotEmpty ? user.email : null;
        _userPhone = user.phone.isNotEmpty ? user.phone : null;

        _profileImageId =
            user.profileImageId.isNotEmpty ? user.profileImageId : null;
        _avatarBytes ??= UserAvatarCache.instance.cachedPhotoFor(user.id);

        if (_birthDate != null) {
          _birthDateController.text = _formatDate(_birthDate!);
        } else {
          _birthDateController.clear();
        }

        _isLoading = false;
      });

      // Fetch the avatar bytes in the background. This doesn't
      // block the rest of the form from showing.
      _loadAvatarBytes(user.id, _profileImageId ?? '');
    } on UserServiceException catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
      });

      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
      });

      _showMessage(context.l10n.couldNotLoadYourProfile2);
    }
  }

  // ============================================================
  // LOAD AVATAR BYTES
  //
  // Served by the shared UserAvatarCache: memory, then disk,
  // then one download through the MinIO-aware transport. The
  // result is rendered with Image.memory — never Image.network.
  // ============================================================

  Future<void> _loadAvatarBytes(String userId, String assetId) async {
    // A spinner only when there is nothing to show yet.
    if (_avatarBytes == null && assetId.isNotEmpty) {
      setState(() {
        _isResolvingAvatar = true;
      });
    }

    try {
      final bytes =
          await UserAvatarCache.instance.photoForKnownId(userId, assetId);

      if (!mounted) return;
      // The photo was changed or removed while this one loaded: a late
      // download must not bring the old photo back.
      if ((_profileImageId ?? '') != assetId) return;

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
  // PICK + UPLOAD + LINK AVATAR
  // ============================================================

  bool get _hasPhoto =>
      (_profileImageId ?? '').isNotEmpty || _avatarBytes != null;

  /// Tapping the photo: with a photo, a choice between a new one and none;
  /// without one, straight to the gallery.
  Future<void> _onAvatarTap() async {
    if (_isUploadingAvatar || _isLoading || _isSaving || _isDeleting) return;
    if (!_hasPhoto) return _onChangeAvatar();
    final l10n = context.l10n;
    final choice = await showNexusActionSheet<String>(
      context,
      title: l10n.changeProfilePhoto,
      actions: [
        NexusSheetAction(
          value: 'new',
          icon: Icons.photo_library_outlined,
          label: l10n.chooseNewPhoto,
          tone: NexusTone.neutral,
        ),
        NexusSheetAction(
          value: 'remove',
          icon: Icons.delete_outline_rounded,
          label: l10n.removePhoto,
          tone: NexusTone.danger,
          danger: true,
        ),
      ],
    );
    if (!mounted) return;
    if (choice == 'new') await _onChangeAvatar();
    if (choice == 'remove') await _onRemoveAvatar();
  }

  /// Clears the photo. The backend has no delete call: the profile is
  /// updated with the nil asset id, which every reader treats as "no
  /// photo", and the user-service marks the old image deletable.
  Future<void> _onRemoveAvatar() async {
    final l10n = context.l10n;
    final confirmed = await showNexusConfirmDialog(
      context,
      title: l10n.removeProfilePhotoQuestion,
      message: l10n.removeProfilePhotoMessage,
      confirmLabel: l10n.removePhoto,
      cancelLabel: l10n.cancel,
      icon: Icons.delete_outline_rounded,
      danger: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isUploadingAvatar = true);
    try {
      final me = await _userService.updateCurrentUser(
        profileImageId: nilAssetId,
      );
      // Every screen drops the photo at once; storing that on disk may
      // finish after the page updates.
      unawaited(UserAvatarCache.instance.removeUserPhoto(me.id));
      if (!mounted) return;
      setState(() {
        _profileImageId = null;
        _avatarBytes = null;
        _isResolvingAvatar = false;
        _avatarChanged = true;
      });
      _showMessage(l10n.profilePhotoRemoved);
    } catch (_) {
      if (mounted) _showMessage(l10n.couldNotRemoveThePhoto);
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  Future<void> _onChangeAvatar() async {
    if (_isUploadingAvatar || _isLoading || _isSaving || _isDeleting) return;
    setState(() => _isUploadingAvatar = true);
    try {
      final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final image = await decodeFramingImage(await picked.readAsBytes());
      try {
        if (!mounted) return;
        Uint8List? uploadedBytes;
        String? uploadedId;
        // Cancel pops with null: nothing is uploaded or changed.
        final saved = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => ProfilePhotoCropScreen(
              image: image,
              onSave: (bytes) async {
                if (!listEquals(uploadedBytes, bytes)) {
                  uploadedId = await _avatarService.uploadProfileImage(
                    bytes: bytes,
                    fileName: 'avatar_${DateTime.now().millisecondsSinceEpoch}.png',
                    mimeType: 'image/png',
                  );
                  uploadedBytes = bytes;
                }

                final assetId = uploadedId!;
                final me = await _userService.updateCurrentUser(profileImageId: assetId);
                await UserAvatarCache.instance.updateUserPhoto(me.id, assetId, bytes);
                if (!mounted) return;
                setState(() {
                  _profileImageId = assetId;
                  _avatarBytes = bytes;
                  _avatarChanged = true;
                });
              },
            ),
          ),
        );
        if (saved != null && mounted) _showMessage(context.l10n.profilePhotoUpdated);
      } finally {
        image.dispose();
      }
    } catch (_) {
      if (mounted) _showMessage(context.l10n.couldNotOpenThisPhoto);
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  // ============================================================
  // SAVE PROFILE
  // ============================================================

  Future<void> _saveProfile() async {
    if (_isSaving || _isLoading) return;

    final displayName = _displayNameController.text.trim();
    final username = _usernameController.text.trim();
    final bio = _bioController.text.trim();

    // ==========================================================
    // VALIDATION
    // ==========================================================

    if (displayName.isEmpty) {
      _showMessage(context.l10n.displayNameCannotBeEmpty);
      return;
    }

    if (username.isEmpty) {
      _showMessage(context.l10n.usernameCannotBeEmpty);
      return;
    }

    if (bio.length > 150) {
      _showMessage(context.l10n.bioCannotBeLongerThan150);
      return;
    }

    // ==========================================================
    // START SAVING
    // ==========================================================

    setState(() {
      _isSaving = true;
    });

    try {
      await _userService.updateCurrentUser(
        username: username,
        displayName: displayName,
        bio: bio,
        birthDate: _birthDate,
      );

      if (!mounted) return;

      _showMessage(context.l10n.profileSavedSuccessfully);

      Navigator.pop(context, true);
    } on UserServiceException catch (e) {
      if (!mounted) return;

      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;

      _showMessage(context.l10n.couldNotSaveYourProfile);
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  // ============================================================
  // DEACTIVATE / DELETE ACCOUNT
  // ============================================================

  Future<void> _onDeactivateAccount() async {
    if (_isDeleting || _isSaving || _isLoading) return;

    if (_userEmail == null && _userPhone == null) {
      _showMessage(
        context.l10n.couldNotDetermineYourAccountContact,
      );
      return;
    }

    final confirmed = await showNexusConfirmDialog(
      context,
      title: context.l10n.deactivateAccount,
      message: context.l10n.deactivateConfirmBody,
      confirmLabel: context.l10n.deactivate,
      icon: Icons.person_off_outlined,
      danger: true,
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isDeleting = true;
    });

    try {
      // This only STARTS the deletion flow and triggers an OTP.
      await _authService.deleteAccount(
        email: _userEmail,
        phone: _userPhone,
      );

      if (!mounted) return;

      // Navigate to OTP confirmation instead of assuming deletion
      // already happened.
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => DeleteAccountOtpScreen(
            email: _userEmail,
            phone: _userPhone,
          ),
        ),
      );
    } on AuthServiceException catch (e) {
      if (!mounted) return;

      _showMessage(authErrorMessage(e, context.l10n));
    } catch (_) {
      if (!mounted) return;

      _showMessage(context.l10n.couldNotStartAccountDeactivation);
    } finally {
      if (mounted) {
        setState(() {
          _isDeleting = false;
        });
      }
    }
  }

  // ============================================================
  // SHOW MESSAGE
  // ============================================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
        ),
      );
  }

  // ============================================================
  // BIRTH DATE
  // ============================================================

  Future<void> _selectBirthDate() async {
    final now = DateTime.now();

    final initialDate = _birthDate ?? DateTime(2002, 5, 15);

    final safeInitialDate = initialDate.isAfter(now) ? now : initialDate;

    final pickedDate = await showDatePicker(
      context: context,
      initialDate: safeInitialDate,
      firstDate: DateTime(1950),
      lastDate: now,
      // Follows the app's light / dark palette instead of a fixed light one.
      builder: (pickerContext, child) {
        final p = NexusScope.of(context);
        return Theme(
          data: Theme.of(pickerContext).copyWith(
            colorScheme: ColorScheme.fromSeed(
              seedColor: p.primary,
              primary: p.primary,
              // The seed picks a dark ink in dark mode: the chosen day could
              // not be read on the burgundy.
              onPrimary: Colors.white,
              brightness: p.isDark ? Brightness.dark : Brightness.light,
            ),
          ),
          child: child!,
        );
      },
    );

    if (pickedDate == null || !mounted) {
      return;
    }

    setState(() {
      _birthDate = DateTime.utc(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
      );

      _birthDateController.text = _formatDate(_birthDate!);
    });
  }

  // ============================================================
  // FORMAT DATE
  // ============================================================

  String _formatDate(DateTime date) {
    return '${date.month.toString().padLeft(2, '0')}/'
        '${date.day.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final isBusy = _isSaving || _isDeleting;

    return PopScope(
      canPop: !_avatarChanged,
      onPopInvokedWithResult: (didPop, _) {
        // System back / gesture after a photo change: pop ourselves so the
        // caller receives `true` and reloads the profile.
        if (!didPop) Navigator.pop(context, true);
      },
      child: _buildScaffold(isBusy),
    );
  }

  Widget _buildScaffold(bool isBusy) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                  child: RiseIn(
                    offsetY: 8,
                    child: Row(
                      children: [
                        NexusBackButton(
                          onPressed: isBusy
                              ? null
                              : () => Navigator.pop(
                                    context,
                                    _avatarChanged ? true : null,
                                  ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            context.l10n.editProfile2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NexusText.title(p),
                          ),
                        ),
                        NexusButton(
                          label: context.l10n.save,
                          trailingIcon: Icons.check_rounded,
                          compact: true,
                          loading: _isSaving,
                          onPressed:
                              _isLoading || isBusy ? null : _saveProfile,
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: _isLoading
                      ? const Center(child: NexusLoader())
                      : SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              RiseIn(
                                delay: const Duration(milliseconds: 60),
                                child: _buildAvatarSection(p),
                              ),
                              const SizedBox(height: 22),
                              RiseIn(
                                delay: const Duration(milliseconds: 120),
                                child: GlassSurface(
                                  radius: 24,
                                  padding: const EdgeInsets.all(18),
                                  child: _buildProfileFields(),
                                ),
                              ),
                              const SizedBox(height: 22),
                              RiseIn(
                                delay: const Duration(milliseconds: 180),
                                child: _buildAccountActions(isBusy),
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  // ============================================================
  // PROFILE IMAGE (tap to change; ring as on the Profile page)
  // ============================================================

  Widget _buildAvatarSection(NexusPalette p) {
    return Column(
      children: [
        Semantics(
          button: true,
          label: context.l10n.changeProfilePhoto,
          child: GestureDetector(
            onTap: _onAvatarTap,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                NexusAvatarRing(
                  size: 108,
                  ringWidth: 4,
                  child: _buildAvatarContent(p),
                ),
                PositionedDirectional(
                  end: 0,
                  bottom: 0,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: p.soft,
                      shape: BoxShape.circle,
                      border: Border.all(color: p.ground, width: 3),
                    ),
                    child: _isUploadingAvatar
                        ? Padding(
                            padding: const EdgeInsets.all(8),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.accent,
                            ),
                          )
                        : Icon(
                            Icons.photo_camera_rounded,
                            size: 16,
                            color: p.softInk,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _isUploadingAvatar
              ? context.l10n.uploadingPhoto2
              : _hasPhoto
              ? context.l10n.tapThePhotoToChangeOrRemoveIt
              : context.l10n.tapThePhotoToChangeIt,
          textAlign: TextAlign.center,
          style: NexusText.small(p),
        ),
      ],
    );
  }

  // ============================================================
  // AVATAR CONTENT (image / placeholder / loading)
  //
  // Image.memory is used instead of Image.network because the
  // signed MinIO URL contains the internal hostname
  // minio-service, which the emulator cannot resolve. Bytes
  // are fetched through AvatarService's redirecting client.
  // ============================================================

  Widget _buildAvatarContent(NexusPalette p) {
    final placeholder = ColoredBox(
      color: p.soft,
      child: Center(
        child: Icon(Icons.person_rounded, size: 48, color: p.softInk),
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
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: p.accent,
            ),
          ),
        ),
      );
    }

    return placeholder;
  }

  // ============================================================
  // PROFILE INFORMATION
  // ============================================================

  Widget _buildProfileFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NexusField(
          label: context.l10n.displayName,
          child: NexusInput(
            controller: _displayNameController,
            hintText: context.l10n.yourName,
            icon: Icons.badge_outlined,
            textInputAction: TextInputAction.next,
          ),
        ),
        const SizedBox(height: 16),
        NexusField(
          label: context.l10n.username,
          child: NexusInput(
            controller: _usernameController,
            hintText: context.l10n.username2,
            icon: Icons.alternate_email_rounded,
            textInputAction: TextInputAction.next,
          ),
        ),
        const SizedBox(height: 16),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _bioController,
          builder: (context, value, child) {
            return NexusField(
              label: context.l10n.bio,
              helper: '${value.text.length} / 150',
              child: child!,
            );
          },
          child: NexusArea(
            controller: _bioController,
            hintText: context.l10n.tellPeopleALittleAboutYourself,
            minLines: 3,
            maxLines: 5,
            maxLength: 150,
          ),
        ),
        const SizedBox(height: 16),
        NexusField(
          label: context.l10n.dateOfBirth,
          child: NexusPickerField(
            text: _birthDateController.text.isEmpty
                ? context.l10n.selectDate
                : _birthDateController.text,
            placeholder: _birthDateController.text.isEmpty,
            icon: Icons.calendar_month_outlined,
            onTap: _selectBirthDate,
          ),
        ),
      ],
    );
  }

  // ============================================================
  // ACCOUNT ACTIONS
  // ============================================================

  Widget _buildAccountActions(bool isBusy) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NexusOverLabel(context.l10n.accountActions),
        const SizedBox(height: 8),
        NexusActionRow(
          icon: Icons.delete_outline_rounded,
          title: _isDeleting ? 'Deactivating...' : context.l10n.deactivateAccount,
          subtitle: context.l10n.deactivateSubtitle,
          danger: true,
          loading: _isDeleting,
          onTap: isBusy ? null : _onDeactivateAccount,
        ),
      ],
    );
  }
}
