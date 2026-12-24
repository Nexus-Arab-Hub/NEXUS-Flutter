import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'otp_screen.dart';
import 'restore_account_screen.dart';
import '../l10n/l10n.dart';
import '../utils/user_messages.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();

  final AuthService _authService = AuthService();

  bool _isLoading = false;

  /// Inline validation message under the email field.
  String? _emailError;

  /// Message returned by the backend (shown in the card).
  String? _apiError;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _onContinue() async {
    final email = _emailController.text.trim();

    if (email.isEmpty) {
      setState(() {
        _emailError = context.l10n.enterYourEmail;
        _apiError = null;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _emailError = null;
      _apiError = null;
    });

    try {
      await _authService.login(
        email: email,
      );

      if (!mounted) return;

      Navigator.push(
        context,
        nexusPushRoute((context) => OtpScreen(
              email: email,
            )),
      );
    } on AuthServiceException catch (e) {
      if (!mounted) return;

      setState(() {
        _apiError = authErrorMessage(e, context.l10n);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _openRestore() {
    Navigator.push(
      context,
      nexusPushRoute((context) => const RestoreAccountScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return NexusAuthLayout(
      topPadding: 40,
      gap: 26,
      children: [
        // Brand row + theme switch
        RiseIn(
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(NexusRadius.md),
                    border: Border.all(color: p.glassBorder),
                  ),
                  child: Image.asset(
                    'assets/images/logo.png',
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      return const Icon(Icons.shield_outlined,
                          color: Color(0xFF7A1426), size: 26);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.l10n.nexus, style: NexusText.title(p)),
                      Text(context.l10n.academicSystem, style: NexusText.cap(p)),
                    ],
                  ),
                ),
                const NexusThemeToggle(),
              ],
            );
          }),
        ),

        // Headline
        RiseIn(
          delay: const Duration(milliseconds: 150),
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return Padding(
              padding: const EdgeInsets.only(top: 30),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NexusHeadline(
                    first: context.l10n.welcomeBackTitle,
                    size: 36,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n.signInSubtitle,
                    style: NexusText.body(p).copyWith(fontSize: 15),
                  ),
                ],
              ),
            );
          }),
        ),

        // Glass card
        RiseIn(
          delay: const Duration(milliseconds: 200),
          child: GlassSurface(
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NexusFieldLabel(context.l10n.universityEmail),
                  const SizedBox(height: 8),
                  NexusTextField(
                    controller: _emailController,
                    icon: Icons.mail_outline_rounded,
                    hintText: context.l10n.studentUniversityEdu,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.email],
                    errorText: _emailError,
                    onChanged: (_) {
                      if (_emailError != null || _apiError != null) {
                        setState(() {
                          _emailError = null;
                          _apiError = null;
                        });
                      }
                    },
                    onSubmitted: (_) {
                      if (!_isLoading) _onContinue();
                    },
                  ),
                  NexusStatusBanner(
                    message: _apiError,
                    kind: NexusStatusKind.error,
                  ),
                  const SizedBox(height: 16),
                  NexusButton(
                    label: context.l10n.continueAction,
                    trailingIcon: Icons.arrow_forward_rounded,
                    loading: _isLoading,
                    onPressed: _isLoading ? null : _onContinue,
                  ),
                ],
              ),
            ),
          ),
        ),

        // Restore deactivated account
        RiseIn(
          delay: const Duration(milliseconds: 260),
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${context.l10n.deactivatedByMistake} ',
                    style: NexusText.small(p)),
                InkWell(
                  onTap: _openRestore,
                  borderRadius: BorderRadius.circular(NexusRadius.sm),
                  child: Padding(
                    // 48 px tall target (it was ~30 px).
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
                    child: Text(
                      context.l10n.restoreMyAccount,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: p.accent,
                      ),
                    ),
                  ),
                ),
              ],
            );
          }),
        ),
      ],
    );
  }
}
