import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';

import '../services/auth_service.dart';
import '../services/avatar_service.dart';
import '../services/user_service.dart';
import 'login_screen.dart';
import 'delete_account_otp_screen.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  // ============================================================
  // SERVICE
  // ============================================================

  final UserService _userService = UserService();
  final AuthService _authService = AuthService();
  final AvatarService _avatarService = AvatarService();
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

      await _userService.updateCurrentUser(profileImageId: assetId);

      if (!mounted) return;

      // Show the just-picked bytes immediately. They already
      // live in memory, so there is no need to round-trip
      // through MinIO (and its internal hostname) just to
      // display the photo we just uploaded.
      setState(() {
        _profileImageId = assetId;
        _avatarBytes = bytes;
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

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Deactivate Account'),
        content: const Text(
          'Are you sure you want to deactivate your account? '
          'You can restore it later by logging in again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Deactivate',
              style: TextStyle(color: Color(0xFFB42335)),
            ),
          ),
        ],
      ),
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
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF7D0418),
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

    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          onPressed: isBusy
              ? null
              : () {
                  Navigator.pop(context);
                },
          icon: const Icon(
            Icons.close_rounded,
            color: Color(0xFF1A1C1E),
          ),
        ),
        title: const Text(
          'Edit Profile',
          style: TextStyle(
            color: Color(0xFF1A1C1E),
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(
              right: 12,
              top: 8,
              bottom: 8,
            ),
            child: ElevatedButton(
              onPressed: _isLoading || isBusy ? null : _saveProfile,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7D0418),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFBFA0A5),
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              child: _isSaving
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Save',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(
                color: Color(0xFF7D0418),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.only(
                left: 10,
                right: 10,
                top: 16,
                bottom: 32,
              ),
              child: Column(
                children: [
                  // ==================================================
                  // PROFILE IMAGE
                  // ==================================================

                  Column(
                    children: [
                      GestureDetector(
                        onTap: _onChangeAvatar,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 92,
                              height: 92,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFFE8E7EA),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        Colors.black.withValues(alpha: 0.08),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: ClipOval(
                                child: _buildAvatarContent(),
                              ),
                            ),
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFDDEAF1),
                                  shape: BoxShape.circle,
                                ),
                                child: _isUploadingAvatar
                                    ? const Padding(
                                        padding: EdgeInsets.all(6),
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Color(0xFF556066),
                                        ),
                                      )
                                    : const Icon(
                                        Icons.edit_rounded,
                                        size: 14,
                                        color: Color(0xFF556066),
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _isUploadingAvatar
                            ? 'Uploading photo...'
                            : 'Tap the photo to change it',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF7D0418),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 22),

                  // ==================================================
                  // PROFILE INFORMATION
                  // ==================================================

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFEDE9EC),
                      ),
                    ),
                    child: Column(
                      children: [
                        // DISPLAY NAME
                        _buildTextField(
                          label: 'Display Name',
                          controller: _displayNameController,
                        ),

                        const SizedBox(height: 16),

                        // USERNAME
                        _buildTextField(
                          label: 'Username',
                          controller: _usernameController,
                        ),

                        const SizedBox(height: 16),

                        // BIO
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Bio',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF7D0418),
                                  ),
                                ),
                                ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: _bioController,
                                  builder: (context, value, child) {
                                    return Text(
                                      '${value.text.length} / 150',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFF838786),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _bioController,
                              maxLength: 150,
                              maxLines: 3,
                              decoration: InputDecoration(
                                counterText: '',
                                filled: true,
                                fillColor: const Color(0xFFEDEBED),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                                contentPadding: const EdgeInsets.all(10),
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF1A1C1E),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        // DATE OF BIRTH
                        _buildSectionLabel('Date of Birth'),
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: _selectBirthDate,
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEDEBED),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _birthDateController.text.isEmpty
                                        ? 'Select date'
                                        : _birthDateController.text,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF1A1C1E),
                                    ),
                                  ),
                                ),
                                const Icon(
                                  Icons.calendar_month_outlined,
                                  size: 17,
                                  color: Color(0xFF7D0418),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // ==================================================
                  // ACCOUNT ACTIONS
                  // ==================================================

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9F0F1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Account Actions',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFFB42335),
                            fontWeight: FontWeight.w500,
                          ),
                        ),

                        const SizedBox(height: 12),

                        InkWell(
                          onTap: isBusy ? null : _onDeactivateAccount,
                          borderRadius: BorderRadius.circular(10),
                          child: Row(
                            children: [
                              _isDeleting
                                  ? const SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Color(0xFFB42335),
                                      ),
                                    )
                                  : const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 17,
                                      color: Color(0xFFB42335),
                                    ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _isDeleting
                                      ? 'Deactivating...'
                                      : 'Deactivate Account',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFFB42335),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 6),

                        const Text(
                          'This will deactivate your account. You can '
                          'restore it by logging in again.',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF838786),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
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

  Widget _buildAvatarContent() {
    if (_avatarBytes != null) {
      return Image.memory(
        _avatarBytes!,
        width: 92,
        height: 92,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return const Icon(
            Icons.person_outline_rounded,
            size: 46,
            color: Color(0xFF838786),
          );
        },
      );
    }

    if (_isResolvingAvatar) {
      return const Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    return const Icon(
      Icons.person_outline_rounded,
      size: 46,
      color: Color(0xFF838786),
    );
  }

  // ============================================================
  // SECTION LABEL
  // ============================================================

  Widget _buildSectionLabel(String text) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          color: Color(0xFF7D0418),
        ),
      ),
    );
  }

  // ============================================================
  // TEXT FIELD
  // ============================================================

  Widget _buildTextField({
    required String label,
    required TextEditingController controller,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionLabel(label),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFFEDEBED),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 12,
            ),
          ),
          style: const TextStyle(
            fontSize: 12,
            color: Color(0xFF1A1C1E),
          ),
        ),
      ],
    );
  }
}
