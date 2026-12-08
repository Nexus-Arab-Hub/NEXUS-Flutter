import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/user_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';
import '../utils/text_direction.dart';

class PrivacySettingsScreen extends StatefulWidget {
  const PrivacySettingsScreen({super.key});

  /// Phone-number visibility is offered only once the app collects and
  /// shows phone numbers; today it has neither.
  static const bool phoneNumbersSupported = false;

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

  // Which visibility card has its options open (presentation only).
  String? _expandedField;

  // ------------------------------------------------------------
  // VISIBILITY OPTIONS (label <-> int mapping)
  // ------------------------------------------------------------

  static List<String> get _visibilityLabels {
    final l = currentL10n();
    return [l.visEveryone, l.visFriends, l.visContacts, l.visNobody];
  }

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

      _showError(context.l10n.couldNotSaveThisSetting);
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

      _showError(context.l10n.couldNotSaveThisSetting);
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
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                  child: RiseIn(
                    child: Row(
                      children: [
                        NexusBackButton(
                          onPressed: () {
                            Navigator.pop(context);
                          },
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            context.l10n.privacyVisibility2,
                            style: NexusText.title(p),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(child: _buildBody(context)),
              ],
            );
          }),
        ),
      ),
    );
  }

  // ------------------------------------------------------------
  // BODY
  // ------------------------------------------------------------

  Widget _buildBody(BuildContext context) {
    final p = NexusScope.of(context);

    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: p.primary),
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
                    context.l10n.couldNotLoadPrivacySettings,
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
                    onPressed: _loadSettings,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RiseIn(child: _buildFootprintCard(p)),
              const SizedBox(height: 20),
              RiseIn(
                delay: const Duration(milliseconds: 80),
                child: _SectionLabel(context.l10n.profileVisibility),
              ),
              const SizedBox(height: 10),
              RiseIn(
                delay: const Duration(milliseconds: 110),
                child: _buildVisibilityCard(
                  icon: Icons.person_outline_rounded,
                  accent: const Color(0xFFE0466A),
                  title: context.l10n.profileAvatar,
                  fieldKey: 'avatar',
                  value: _avatarVisibility,
                  onChanged: (value) {
                    _updateVisibility(
                      fieldKey: 'avatar',
                      newValue: value,
                      previousValue: _avatarVisibility,
                      applyLocally: (v) => _avatarVisibility = v,
                    );
                  },
                ),
              ),
              // The app has no phone number to show yet (sign-up is by
              // email and no screen displays one), so its visibility row
              // stays hidden until phone numbers exist. The stored setting
              // is kept and sent back unchanged.
              if (PrivacySettingsScreen.phoneNumbersSupported) ...[
              const SizedBox(height: 12),
              RiseIn(
                delay: const Duration(milliseconds: 150),
                child: _buildVisibilityCard(
                  icon: Icons.person_outline_rounded,
                  accent: const Color(0xFF2F9E6B),
                  title: context.l10n.phoneNumber,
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
              ),
              ],
              const SizedBox(height: 12),
              RiseIn(
                delay: const Duration(milliseconds: 190),
                child: _buildVisibilityCard(
                  icon: Icons.person_outline_rounded,
                  accent: const Color(0xFF5B8DEF),
                  title: context.l10n.emailAddress,
                  fieldKey: 'email',
                  value: _emailVisibility,
                  onChanged: (value) {
                    _updateVisibility(
                      fieldKey: 'email',
                      newValue: value,
                      previousValue: _emailVisibility,
                      applyLocally: (v) => _emailVisibility = v,
                    );
                  },
                ),
              ),
              const SizedBox(height: 20),
              RiseIn(
                delay: const Duration(milliseconds: 220),
                child: _SectionLabel(context.l10n.interactions),
              ),
              const SizedBox(height: 10),
              RiseIn(
                delay: const Duration(milliseconds: 250),
                child: _buildSwitchCard(
                  icon: Icons.done_all_rounded,
                  accent: const Color(0xFF2F9E6B),
                  title: context.l10n.readReceipts,
                  description:
                      "Let others see when you've read their messages.",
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
              ),
              const SizedBox(height: 12),
              RiseIn(
                delay: const Duration(milliseconds: 290),
                child: _buildSwitchCard(
                  icon: Icons.search_rounded,
                  accent: const Color(0xFF5B8DEF),
                  title: context.l10n.discoverability,
                  description:
                      context.l10n.allowUsersToFindYouBy,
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
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================================
  // FOOTPRINT HERO
  // ============================================================

  Widget _buildFootprintCard(NexusPalette p) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            color: p.primary.withValues(alpha: p.isDark ? .5 : .82),
            border: Border.all(color: Colors.white.withValues(alpha: .25)),
          ),
          child: Stack(
            children: [
              const Positioned.fill(
                child: SheenSweep(
                  opacity: .16,
                  delay: Duration(milliseconds: 700),
                ),
              ),
              Positioned(
                left: 40,
                right: 40,
                top: 0,
                height: 1.5,
                child: ColoredBox(color: Colors.white.withValues(alpha: .35)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .22),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Icon(
                        Icons.verified_user_outlined,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      context.l10n.yourDigitalFootprint,
                      style: AppTypography.asSerif(TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.44,
                        color: Colors.white,
                      )),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.l10n.privacyIntro,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFFF6DCDF),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================================
  // VISIBILITY CARD (options expand inside the card)
  // ============================================================

  Widget _buildVisibilityCard({
    required IconData icon,
    required Color accent,
    required String title,
    required String fieldKey,
    required int value,
    required ValueChanged<int> onChanged,
  }) {
    final isSaving = _savingField == fieldKey;
    final expanded = _expandedField == fieldKey;

    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final tile = nexusChipColors(accent, p);
      return GlassSurface(
        radius: 22,
        padding: const EdgeInsets.all(14),
        interactive: true,
        child: AnimatedSize(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  NexusIconTile(
                    icon: icon,
                    background: tile.bg,
                    foreground: tile.fg,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ContentText(title, style: NexusText.strong(p)),
                        const SizedBox(height: 2),
                        Text(
                          context.l10n.chooseWhoCanSeeThisInformation,
                          style: NexusText.cap(p),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: isSaving
                        ? SizedBox(
                            key: const ValueKey('saving'),
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.primary,
                            ),
                          )
                        : PressScale(
                            key: ValueKey('chip-$value'),
                            pressedScale: .94,
                            child: GestureDetector(
                              onTap: () => setState(() {
                                _expandedField = expanded ? null : fieldKey;
                              }),
                              child: Container(
                                height: 36,
                                padding:
                                    const EdgeInsetsDirectional.fromSTEB(12, 0, 8, 0),
                                decoration: BoxDecoration(
                                  color: p.soft,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _labelFor(value),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: p.softInk,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    AnimatedRotation(
                                      turns: expanded ? .5 : 0,
                                      duration:
                                          const Duration(milliseconds: 260),
                                      child: Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 18,
                                        color: p.softInk,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
              if (expanded) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < _visibilityLabels.length; i++)
                      _optionPill(
                        p,
                        label: _visibilityLabels[i],
                        selected: _labelFor(value) == _visibilityLabels[i],
                        delay: i,
                        onTap: () {
                          setState(() => _expandedField = null);
                          if (_labelFor(value) != _visibilityLabels[i]) {
                            onChanged(_valueFor(_visibilityLabels[i]));
                          }
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    });
  }

  Widget _optionPill(
    NexusPalette p, {
    required String label,
    required bool selected,
    required int delay,
    required VoidCallback onTap,
  }) {
    return RiseIn(
      delay: Duration(milliseconds: 40 * delay),
      offsetY: 8,
      child: PressScale(
        pressedScale: .93,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: selected
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [p.primaryTop, p.primary, p.primaryBottom],
                      stops: const [0, .6, 1],
                    )
                  : null,
              color: selected
                  ? null
                  : (p.isDark
                      ? Colors.white.withValues(alpha: .06)
                      : Colors.white.withValues(alpha: .85)),
              border: Border.all(
                color: selected ? Colors.transparent : p.inputBorder,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : p.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // SWITCH CARD
  // ============================================================

  Widget _buildSwitchCard({
    required IconData icon,
    required Color accent,
    required String title,
    required String description,
    required String fieldKey,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final isSaving = _savingField == fieldKey;

    return Builder(builder: (context) {
      final p = NexusScope.of(context);
      final tile = nexusChipColors(accent, p);
      return GlassSurface(
        radius: 22,
        padding: const EdgeInsets.all(14),
        interactive: true,
        child: Row(
          children: [
            NexusIconTile(
              icon: icon,
              background: tile.bg,
              foreground: tile.fg,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ContentText(title, style: NexusText.strong(p)),
                  const SizedBox(height: 2),
                  ContentText(description, style: NexusText.cap(p)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: isSaving
                  ? SizedBox(
                      key: const ValueKey('saving'),
                      width: 52,
                      height: 32,
                      child: Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.primary,
                          ),
                        ),
                      ),
                    )
                  : NexusSwitch(
                      key: const ValueKey('switch'),
                      value: value,
                      semanticLabel: title,
                      onChanged: onChanged,
                    ),
            ),
          ],
        ),
      );
    });
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 2),
      child: Text(text.toUpperCase(), style: NexusText.over(p)),
    );
  }
}
