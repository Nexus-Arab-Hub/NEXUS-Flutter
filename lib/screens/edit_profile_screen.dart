import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';

import '../services/auth_service.dart';
import '../services/avatar_service.dart';
import '../services/user_avatar_cache.dart';
import '../services/user_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'delete_account_otp_screen.dart';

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
  // _avatarBytes    -> the raw image bytes fetched through
  //                    AvatarService.downloadAssetBytes().
  //
  // We NEVER pass the backend's download URL to Image.network.
  // That URL is signed for the internal MinIO host
  // (minio-service:9000), which the Android emulator cannot
  // resolve. Image.network uses Flutter's default HttpClient,
  // so it would fail DNS lookup and fall back to the
  // placeholder. downloadAssetBytes() uses the custom
  // _minioClient that keeps the signed Host header but
  // physically connects to 10.0.2.2.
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

        if (_birthDate != null) {
          _birthDateController.text = _formatDate(_birthDate!);
        } else {
          _birthDateController.clear();
        }

        _isLoading = false;
      });

      // Fetch the avatar bytes in the background. This doesn't
      // block the rest of the form from showing.
      if (_profileImageId != null) {
        _loadAvatarBytes(_profileImageId!);
      }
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

      _showMessage('Could not load your profile.');
    }
  }

  // ============================================================
  // LOAD AVATAR BYTES
  //
  // Resolves the asset_id into a signed download URL, then
  // fetches the bytes through AvatarService so the MinIO
  // connection is redirected to 10.0.2.2. The result is
  // rendered with Image.memory — never Image.network.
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
      // Non-fatal: just fall back to the placeholder icon.
      if (!mounted) return;

      setState(() {
        _avatarBytes = null;
      });
    } catch (_) {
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
  // PICK + UPLOAD + LINK AVATAR
  // ============================================================

  Future<void> _onChangeAvatar() async {
    if (_isUploadingAvatar || _isLoading || _isSaving || _isDeleting) return;

    final XFile? picked = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 90,
    );

    if (picked == null || !mounted) return;

    setState(() {
      _isUploadingAvatar = true;
    });

    try {
      // --------------------------------------------------------
      // 1. Read the file's raw bytes.
      // --------------------------------------------------------

      final bytes = await picked.readAsBytes();

      // --------------------------------------------------------
      // 2. Figure out its mime type. image_picker sometimes
      //    knows it directly (mostly on web); otherwise fall
      //    back to guessing from the file name/extension.
      // --------------------------------------------------------

      final mimeType = picked.mimeType ??
          lookupMimeType(picked.name) ??
          'image/jpeg';

      // --------------------------------------------------------
      // 2b. Make sure we always have a non-empty file name.
      //
      // picked.name can come back empty for images that reached
      // the device via drag & drop or `adb push` on an emulator,
      // since they sometimes don't carry a proper display name.
      // The backend requires original_filename, so we generate a
      // safe fallback here rather than letting the request fail.
      // --------------------------------------------------------

      final safeFileName = _safeFileName(picked.name, mimeType);

      // --------------------------------------------------------
      // 3. Upload: request presigned URL + PUT bytes to MinIO.
      //    Returns the new asset_id (NOT yet linked to the user).
      // --------------------------------------------------------

      final assetId = await _avatarService.uploadProfileImage(
        bytes: bytes,
        fileName: safeFileName,
        mimeType: mimeType,
      );

      // --------------------------------------------------------
      // 4. Link the asset to the user profile. This is the step
      //    that's easy to forget — without it the image is
      //    uploaded but orphaned.
      // --------------------------------------------------------

      final me = await _userService.updateCurrentUser(profileImageId: assetId);

      // Every avatar in the app shows the new photo now, with no download.
      await UserAvatarCache.instance.updateUserPhoto(me.id, assetId, bytes);

      if (!mounted) return;

      // Show the just-picked bytes immediately. They already
      // live in memory, so there is no need to round-trip
      // through MinIO (and its internal hostname) just to
      // display the photo we just uploaded.
      setState(() {
        _profileImageId = assetId;
        _avatarBytes = bytes;
        _avatarChanged = true;
      });

      if (!mounted) return;

      _showMessage('Profile photo updated.');
    } on AvatarServiceException catch (e) {
      if (!mounted) return;

      _showMessage(e.message);
    } on UserServiceException catch (e) {
      if (!mounted) return;

      // The image uploaded successfully to storage, but linking it
      // to the profile failed. Surface this distinctly so it's
      // clear the photo isn't actually orphaned by design — the
      // user can just retry.
      _showMessage(
        'Image uploaded, but could not be linked to your profile: '
        '${e.message}',
      );
    } catch (_) {
      if (!mounted) return;

      _showMessage('Could not update your profile photo.');
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingAvatar = false;
        });
      }
    }
  }

  // ============================================================
  // SAFE FILE NAME
  //
  // Returns picked.name if it's usable, otherwise generates one
  // like "avatar_1735232000000.jpg" using the mime type to pick
  // the right extension.
  // ============================================================

  String _safeFileName(String rawName, String mimeType) {
    final trimmed = rawName.trim();

    if (trimmed.isNotEmpty) {
      return trimmed;
    }

    final extension = _extensionForMimeType(mimeType);
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    return 'avatar_$timestamp.$extension';
  }

  String _extensionForMimeType(String mimeType) {
    switch (mimeType.toLowerCase()) {
      case 'image/png':
        return 'png';
      case 'image/webp':
        return 'webp';
      case 'image/heic':
        return 'heic';
      case 'image/gif':
        return 'gif';
      case 'image/jpeg':
      default:
        return 'jpg';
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
      _showMessage('Display name cannot be empty.');
      return;
    }

    if (username.isEmpty) {
      _showMessage('Username cannot be empty.');
      return;
    }

    if (bio.length > 150) {
      _showMessage('Bio cannot be longer than 150 characters.');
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

      _showMessage('Profile saved successfully.');

      Navigator.pop(context, true);
    } on UserServiceException catch (e) {
      if (!mounted) return;

      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;

      _showMessage('Could not save your profile.');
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
        'Could not determine your account contact info. Please try again.',
      );
      return;
    }

    final confirmed = await showNexusConfirmDialog(
      context,
      title: 'Deactivate Account',
      message: 'Are you sure you want to deactivate your account? '
          'You can restore it later by logging in again.',
      confirmLabel: 'Deactivate',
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

      _showMessage(e.message);
    } catch (_) {
      if (!mounted) return;

      _showMessage('Could not start account deactivation.');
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
                            'Edit Profile',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NexusText.title(p),
                          ),
                        ),
                        NexusButton(
                          label: 'Save',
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
          label: 'Change profile photo',
          child: GestureDetector(
            onTap: _onChangeAvatar,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                NexusAvatarRing(
                  size: 108,
                  ringWidth: 4,
                  child: _buildAvatarContent(p),
                ),
                Positioned(
                  right: 0,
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
                              color: p.primary,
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
              ? 'Uploading photo...'
              : 'Tap the photo to change it',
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
              color: p.primary,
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
          label: 'Display Name',
          child: NexusInput(
            controller: _displayNameController,
            hintText: 'Your name',
            icon: Icons.badge_outlined,
            textInputAction: TextInputAction.next,
          ),
        ),
        const SizedBox(height: 16),
        NexusField(
          label: 'Username',
          child: NexusInput(
            controller: _usernameController,
            hintText: 'username',
            icon: Icons.alternate_email_rounded,
            textInputAction: TextInputAction.next,
          ),
        ),
        const SizedBox(height: 16),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _bioController,
          builder: (context, value, child) {
            return NexusField(
              label: 'Bio',
              helper: '${value.text.length} / 150',
              child: child!,
            );
          },
          child: NexusArea(
            controller: _bioController,
            hintText: 'Tell people a little about yourself',
            minLines: 3,
            maxLines: 5,
            maxLength: 150,
          ),
        ),
        const SizedBox(height: 16),
        NexusField(
          label: 'Date of Birth',
          child: NexusPickerField(
            text: _birthDateController.text.isEmpty
                ? 'Select date'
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
        const NexusOverLabel('Account Actions'),
        const SizedBox(height: 8),
        NexusActionRow(
          icon: Icons.delete_outline_rounded,
          title: _isDeleting ? 'Deactivating...' : 'Deactivate Account',
          subtitle: 'This will deactivate your account. You can '
              'restore it by logging in again.',
          danger: true,
          loading: _isDeleting,
          onTap: isBusy ? null : _onDeactivateAccount,
        ),
      ],
    );
  }
}
