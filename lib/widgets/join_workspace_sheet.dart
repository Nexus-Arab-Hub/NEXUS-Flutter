import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../models/workspace_model.dart';
import '../services/workspace_service.dart';
import '../utils/user_messages.dart';
import '../core/theme/app_typography.dart';

class JoinWorkspaceSheet extends StatefulWidget {
  const JoinWorkspaceSheet({super.key, this.onJoin});

  /// Joins with the code. The sheet stays open while it runs (Join shows a
  /// spinner), shows a failure inline under the code and keeps the code to
  /// fix. On success it closes with the joined workspace. It used to close
  /// first and show the server's raw error ("workspace not found") in a
  /// snackbar afterwards, with the code gone.
  final Future<WorkspaceModel> Function(String code)? onJoin;

  @override
  State<JoinWorkspaceSheet> createState() => _JoinWorkspaceSheetState();
}

class _JoinWorkspaceSheetState extends State<JoinWorkspaceSheet> {
  final TextEditingController _codeController = TextEditingController();
  bool _joining = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _codeController.text.trim().toUpperCase();

    if (code.length != 8 || _joining) {
      return;
    }

    final onJoin = widget.onJoin;
    if (onJoin == null) {
      Navigator.pop(context, code);
      return;
    }

    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final joined = await onJoin(code);
      if (mounted) Navigator.pop(context, joined);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _joining = false;
        _error = joinErrorMessage(e, context.l10n);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _codeController.text.trim();
    final canJoin = code.length == 8;

    return NexusSheetFrame(
      child: Builder(builder: (context) {
        final p = NexusScope.of(context);
        final blue = nexusChipColors(const Color(0xFF5B8DEF), p);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.joinWorkspace,
                    style: AppTypography.asSerif(TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.44,
                      color: p.ink,
                    )),
                  ),
                ),
                NexusCloseButton(
                  onPressed: () {
                    if (!_joining) Navigator.pop(context);
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: blue.bg.withValues(alpha: p.isDark ? 1 : .8),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  const NexusIconTile(
                    icon: Icons.key_rounded,
                    background: Color(0xFF5B8DEF),
                    foreground: Colors.white,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      context.l10n.joinCodeHelp,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: blue.fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            NexusFieldLabel(context.l10n.joinCodeLabel),
            const SizedBox(height: 10),
            _CodeBoxes(
              controller: _codeController,
              onChanged: () => setState(() => _error = null),
              onSubmitted: _submit,
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.error_outline_rounded, size: 18, color: p.danger),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _error!,
                        key: const ValueKey('join-error'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            NexusButton(
              label: context.l10n.join,
              leadingIcon: Icons.login_rounded,
              loading: _joining,
              onPressed: canJoin && !_joining ? _submit : null,
            ),
          ],
        );
      }),
    );
  }
}

/// Eight glass boxes in front of one invisible text field (same input
/// rules as before: letters/digits only, upper-case, max 8).
class _CodeBoxes extends StatefulWidget {
  const _CodeBoxes({
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;

  @override
  State<_CodeBoxes> createState() => _CodeBoxesState();
}

class _CodeBoxesState extends State<_CodeBoxes> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final text = widget.controller.text;
    return SizedBox(
      height: 54,
      child: Stack(
        children: [
          Row(
            children: [
              for (var i = 0; i < 8; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _box(
                    p,
                    char: i < text.length ? text[i] : '',
                    current: _focus.hasFocus &&
                        (i == text.length || (text.length == 8 && i == 7)),
                    index: i,
                  ),
                ),
              ],
            ],
          ),
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: widget.controller,
                focusNode: _focus,
                autofocus: true,
                onChanged: (_) {
                  setState(() {});
                  widget.onChanged();
                },
                onSubmitted: (_) => widget.onSubmitted(),
                textCapitalization: TextCapitalization.characters,
                maxLength: 8,
                showCursor: false,
                enableInteractiveSelection: false,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                  UpperCaseTextFormatter(),
                ],
                decoration: const InputDecoration(
                  counterText: '',
                  border: InputBorder.none,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _box(
    NexusPalette p, {
    required String char,
    required bool current,
    required int index,
  }) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: 360 + index * 45),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(scale: .7 + .3 * t, child: child),
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: char.isNotEmpty || current ? p.inputFocusFill : p.inputFill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: current ? p.focusBorder : p.inputBorder,
            width: current ? 2 : 1,
          ),
          boxShadow: current
              ? [
                  BoxShadow(
                    color: p.focusBorder.withValues(alpha: .14),
                    spreadRadius: 3,
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
          child: Text(
            char,
            key: ValueKey('$index-$char'),
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: p.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(
      text: newValue.text.toUpperCase(),
      selection: newValue.selection,
    );
  }
}

/// The join failure in words the user can act on.
String joinErrorMessage(Object error, AppLocalizations l10n) {
  if (error is WorkspaceServiceException) {
    switch (error.statusCode) {
      case 404:
        return l10n.joinCodeNotFound;
      case 409:
        return l10n.joinAlreadyMember;
    }
  }
  return userMessageFor(error, l10n: l10n);
}
