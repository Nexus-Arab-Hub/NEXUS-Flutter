import 'package:flutter/material.dart';

import '../services/user_service.dart';

class PrivacySettingsScreen extends StatefulWidget {
  const PrivacySettingsScreen({super.key});

  @override
  State<PrivacySettingsScreen> createState() =>
      _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends State<PrivacySettingsScreen> {
  // ------------------------------------------------------------
  // SERVICE
  // ------------------------------------------------------------

  final UserService _userService = UserService();

  // ------------------------------------------------------------
  // LOAD / ERROR STATE
  // ------------------------------------------------------------

  bool _isLoading = true;
  String? _errorMessage;

  // ------------------------------------------------------------
  // LOCAL STATE
  //
  // Stored as int codes matching PrivacySettings/Visibility enum
  // (0 = EVERYONE, 1 = FRIENDS, 2 = CONTACTS, 3 = NOBODY),
  // converted to/from display strings for the UI.
  // ------------------------------------------------------------

  int _avatarVisibility = 0;
  int _phoneVisibility = 2;
  int _emailVisibility = 1;

  bool _readReceiptsEnabled = true;
  bool _findByUsername = false;

  // Tracks which individual tile/switch is currently saving, so
  // only that one shows a busy indicator instead of blocking the
  // whole screen.
  String? _savingField;

  // ------------------------------------------------------------
  // VISIBILITY OPTIONS (label <-> int mapping)
  // ------------------------------------------------------------

  static const List<String> _visibilityLabels = [
    'Everyone',
    'Friends',
    'Contacts',
    'Nobody',
  ];

  String _labelFor(int value) {
    if (value < 0 || value >= _visibilityLabels.length) {
      return _visibilityLabels[0];
    }
    return _visibilityLabels[value];
  }

  int _valueFor(String label) {
    final index = _visibilityLabels.indexOf(label);
    return index == -1 ? 0 : index;
  }

  // ------------------------------------------------------------
  // INIT
  // ------------------------------------------------------------

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _userService.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------
  // LOAD SETTINGS
  // ------------------------------------------------------------

  Future<void> _loadSettings() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final settings = await _userService.getPrivacySettings();
      PrivacySettingsStore.update(settings);

      if (!mounted) return;

      setState(() {
        _avatarVisibility = settings.avatarVisibility;
        _phoneVisibility = settings.phoneVisibility;
        _emailVisibility = settings.emailVisibility;
        _readReceiptsEnabled = settings.readReceiptsEnabled;
        _findByUsername = settings.findByUsername;

        _isLoading = false;
      });
    } on UserServiceException catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _errorMessage = 'Could not load your privacy settings.';
      });
    }
  }

  // ------------------------------------------------------------
  // SHOW ERROR SNACKBAR
  // ------------------------------------------------------------

  void _showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ------------------------------------------------------------
  // UPDATE VISIBILITY FIELD (optimistic + rollback)
  // ------------------------------------------------------------

  Future<void> _updateVisibility({
    required String fieldKey,
    required int newValue,
    required int previousValue,
    required void Function(int) applyLocally,
  }) async {
    setState(() {
      applyLocally(newValue);
      _savingField = fieldKey;
    });

    try {
      final current = PrivacySettingsStore.current ??
          PrivacySettings(
            avatarVisibility: _avatarVisibility,
            phoneVisibility: _phoneVisibility,
            emailVisibility: _emailVisibility,
            lastSeenVisibility: 3,
            readReceiptsEnabled: _readReceiptsEnabled,
            findByUsername: _findByUsername,
          );

      PrivacySettings updated = current;
      switch (fieldKey) {
        case 'avatar':
          await _userService.updatePrivacySettings(
            avatarVisibility: newValue,
          );
          updated = current.copyWith(avatarVisibility: newValue);
          break;
        case 'phone':
          await _userService.updatePrivacySettings(
            phoneVisibility: newValue,
          );
          updated = current.copyWith(phoneVisibility: newValue);
          break;
        case 'email':
          await _userService.updatePrivacySettings(
            emailVisibility: newValue,
          );
          updated = current.copyWith(emailVisibility: newValue);
          break;
      }
      PrivacySettingsStore.update(updated);
    } on UserServiceException catch (e) {
      if (!mounted) return;

      setState(() {
        applyLocally(previousValue);
      });

      _showError(e.message);
    } catch (_) {
      if (!mounted) return;

      setState(() {
        applyLocally(previousValue);
      });

      _showError('Could not save this setting.');
    } finally {
      if (mounted) {
        setState(() {
          _savingField = null;
        });
      }
    }
  }

  // ------------------------------------------------------------
  // UPDATE SWITCH FIELD (optimistic + rollback)
  // ------------------------------------------------------------

  Future<void> _updateSwitch({
    required String fieldKey,
    required bool newValue,
    required bool previousValue,
    required void Function(bool) applyLocally,
  }) async {
    setState(() {
      applyLocally(newValue);
      _savingField = fieldKey;
    });

    try {
      final current = PrivacySettingsStore.current ??
          PrivacySettings(
            avatarVisibility: _avatarVisibility,
            phoneVisibility: _phoneVisibility,
            emailVisibility: _emailVisibility,
            lastSeenVisibility: 3,
            readReceiptsEnabled: _readReceiptsEnabled,
            findByUsername: _findByUsername,
          );

      PrivacySettings updated = current;
      switch (fieldKey) {
        case 'readReceipts':
          await _userService.updatePrivacySettings(
            readReceiptsEnabled: newValue,
          );
          updated = current.copyWith(readReceiptsEnabled: newValue);
          break;
        case 'findByUsername':
          await _userService.updatePrivacySettings(
            findByUsername: newValue,
          );
          updated = current.copyWith(findByUsername: newValue);
          break;
      }
      PrivacySettingsStore.update(updated);
    } on UserServiceException catch (e) {
      if (!mounted) return;

      setState(() {
        applyLocally(previousValue);
      });

      _showError(e.message);
    } catch (_) {
      if (!mounted) return;

      setState(() {
        applyLocally(previousValue);
      });

      _showError('Could not save this setting.');
    } finally {
      if (mounted) {
        setState(() {
          _savingField = null;
        });
      }
    }
  }

  // ------------------------------------------------------------
  // BUILD
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        centerTitle: true,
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
          'Privacy & Visibility',
          style: TextStyle(
            color: Color(0xFF1A1C1E),
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: _buildBody(),
    );
  }

  // ------------------------------------------------------------
  // BODY
  // ------------------------------------------------------------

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
                'Could not load privacy settings',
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
                onPressed: _loadSettings,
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

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // --------------------------------------------------
          // DIGITAL FOOTPRINT HEADER
          // --------------------------------------------------

          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: 28,
              vertical: 26,
            ),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFDCEAF0),
                  Color(0xFFD7E4EB),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF4F8FA),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.admin_panel_settings_outlined,
                    color: Color(0xFF7D0418),
                    size: 28,
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Your Digital Footprint',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF556066),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Control who sees your personal\n'
                  'information and activity across the\n'
                  'network.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: Color(0xFF838786),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          // --------------------------------------------------
          // PROFILE VISIBILITY
          // --------------------------------------------------

          const Padding(
            padding: EdgeInsets.only(left: 6),
            child: Text(
              'PROFILE VISIBILITY',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.7,
                color: Color(0xFF7D0418),
              ),
            ),
          ),

          const SizedBox(height: 8),

          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFFF3F1F4),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                _buildVisibilityTile(
                  icon: Icons.account_circle_outlined,
                  title: 'Profile Avatar',
                  fieldKey: 'avatar',
                  value: _avatarVisibility,
                  isFirst: true,
                  onChanged: (value) {
                    _updateVisibility(
                      fieldKey: 'avatar',
                      newValue: value,
                      previousValue: _avatarVisibility,
                      applyLocally: (v) => _avatarVisibility = v,
                    );
                  },
                ),
                _buildDivider(),
                _buildVisibilityTile(
                  icon: Icons.phone_outlined,
                  title: 'Phone Number',
                  fieldKey: 'phone',
                  value: _phoneVisibility,
                  onChanged: (value) {
                    _updateVisibility(
                      fieldKey: 'phone',
                      newValue: value,
                      previousValue: _phoneVisibility,
                      applyLocally: (v) => _phoneVisibility = v,
                    );
                  },
                ),
                _buildDivider(),
                _buildVisibilityTile(
                  icon: Icons.mail_outline_rounded,
                  title: 'Email Address',
                  fieldKey: 'email',
                  value: _emailVisibility,
                  isLast: true,
                  onChanged: (value) {
                    _updateVisibility(
                      fieldKey: 'email',
                      newValue: value,
                      previousValue: _emailVisibility,
                      applyLocally: (v) => _emailVisibility = v,
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 26),

          // --------------------------------------------------
          // INTERACTIONS
          // --------------------------------------------------

          const Padding(
            padding: EdgeInsets.only(left: 6),
            child: Text(
              'INTERACTIONS',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.7,
                color: Color(0xFF7D0418),
              ),
            ),
          ),

          const SizedBox(height: 8),

          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFFF3F1F4),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                _buildSwitchTile(
                  title: 'Read Receipts',
                  description:
                      "Let others know when you've read their messages.",
                  fieldKey: 'readReceipts',
                  value: _readReceiptsEnabled,
                  onChanged: (value) {
                    _updateSwitch(
                      fieldKey: 'readReceipts',
                      newValue: value,
                      previousValue: _readReceiptsEnabled,
                      applyLocally: (v) => _readReceiptsEnabled = v,
                    );
                  },
                ),
                _buildDivider(),
                _buildSwitchTile(
                  title: 'Discoverability',
                  description:
                      'Allow users to find you by searching your @username.',
                  fieldKey: 'findByUsername',
                  value: _findByUsername,
                  onChanged: (value) {
                    _updateSwitch(
                      fieldKey: 'findByUsername',
                      newValue: value,
                      previousValue: _findByUsername,
                      applyLocally: (v) => _findByUsername = v,
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // VISIBILITY TILE
  // ============================================================

  Widget _buildVisibilityTile({
    required IconData icon,
    required String title,
    required String fieldKey,
    required int value,
    required ValueChanged<int> onChanged,
    bool isFirst = false,
    bool isLast = false,
  }) {
    final isSaving = _savingField == fieldKey;

    return InkWell(
      borderRadius: BorderRadius.vertical(
        top: isFirst ? const Radius.circular(14) : Radius.zero,
        bottom: isLast ? const Radius.circular(14) : Radius.zero,
      ),
      onTap: isSaving
          ? null
          : () {
              _showVisibilityPicker(
                title: title,
                currentValue: _labelFor(value),
                onChanged: (label) => onChanged(_valueFor(label)),
              );
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: title == 'Profile Avatar'
                    ? const Color(0xFFB42335)
                    : const Color(0xFFDCEAF0),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 19,
                color: title == 'Profile Avatar'
                    ? Colors.white
                    : const Color(0xFF556066),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1A1C1E),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _labelFor(value),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF556066),
                    ),
                  ),
                ],
              ),
            ),
            if (isSaving)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF7D0418),
                ),
              )
            else
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 21,
                color: Color(0xFF7D0418),
              ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // SWITCH TILE
  // ============================================================

  Widget _buildSwitchTile({
    required String title,
    required String description,
    required String fieldKey,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final isSaving = _savingField == fieldKey;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1C1E),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF7D0418),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isSaving)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF7D0418),
              ),
            )
          else
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Colors.white,
              activeTrackColor: const Color(0xFF990019),
              inactiveThumbColor: const Color(0xFF5E4A4A),
              inactiveTrackColor: const Color(0xFFD9D4D6),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
        ],
      ),
    );
  }

  // ============================================================
  // DIVIDER
  // ============================================================

  Widget _buildDivider() {
    return const Padding(
      padding: EdgeInsets.only(left: 60),
      child: Divider(
        height: 1,
        thickness: 0.6,
        color: Color(0xFFE0DDE0),
      ),
    );
  }

  // ============================================================
  // VISIBILITY PICKER
  // ============================================================

  void _showVisibilityPicker({
    required String title,
    required String currentValue,
    required ValueChanged<String> onChanged,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFFAF9FC),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD5D1D4),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1C1E),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Choose who can see this information.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF838786)),
                ),
                const SizedBox(height: 16),
                ..._visibilityLabels.map(
                  (option) {
                    final isSelected = option == currentValue;

                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 4,
                      ),
                      title: Text(
                        option,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              isSelected ? FontWeight.w600 : FontWeight.w400,
                          color: const Color(0xFF1A1C1E),
                        ),
                      ),
                      trailing: isSelected
                          ? const Icon(
                              Icons.check_rounded,
                              color: Color(0xFF7D0418),
                            )
                          : null,
                      onTap: () {
                        onChanged(option);
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}