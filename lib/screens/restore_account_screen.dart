import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'restore_account_otp_screen.dart';

class RestoreAccountScreen extends StatefulWidget {
  const RestoreAccountScreen({super.key});

  @override
  State<RestoreAccountScreen> createState() => _RestoreAccountScreenState();
}

class _RestoreAccountScreenState extends State<RestoreAccountScreen> {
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
    _authService.dispose();
    super.dispose();
  }

  Future<void> _onContinue() async {
    final email = _emailController.text.trim();

    if (email.isEmpty) {
      setState(() {
        _emailError = 'Please enter your university email.';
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
      // This only STARTS the restore flow and triggers an OTP.
      await _authService.restoreAccount(email: email);

      if (!mounted) return;

      Navigator.push(
        context,
        nexusPushRoute((context) => RestoreAccountOtpScreen(
              email: email,
            )),
      );
    } on AuthServiceException catch (e) {
      if (!mounted) return;

      setState(() {
        _apiError = e.message;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return NexusAuthLayout(
      topPadding: 16,
      children: [
        RiseIn(
          child: Align(
            alignment: Alignment.centerLeft,
            child: NexusBackButton(
              onPressed: _isLoading
                  ? null
                  : () {
                      Navigator.pop(context);
                    },
            ),
          ),
        ),

        // Slate restore tile
        RiseIn(
          delay: const Duration(milliseconds: 50),
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.lerp(p.slate, Colors.white, .12)!,
                      p.slate,
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: p.slate.withValues(alpha: .35),
                      blurRadius: 34,
                      offset: const Offset(0, 16),
                    ),
                  ],
                ),
                child: const SteadySpin(
                  child: Icon(Icons.restore_rounded,
                      size: 36, color: Colors.white),
                ),
              ),
            );
          }),
        ),

        RiseIn(
          delay: const Duration(milliseconds: 100),
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const NexusHeadline(first: 'Restore your', second: 'account.'),
                const SizedBox(height: 10),
                Text(
                  'Enter your university email to reactivate your account',
                  style: NexusText.body(p),
                ),
              ],
            );
          }),
        ),

        RiseIn(
          delay: const Duration(milliseconds: 150),
          child: GlassSurface(
            sheen: true,
            sheenDelay: const Duration(milliseconds: 1200),
            interactive: true,
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const NexusFieldLabel('University email'),
                  const SizedBox(height: 8),
                  NexusTextField(
                    controller: _emailController,
                    enabled: !_isLoading,
                    icon: Icons.mail_outline_rounded,
                    hintText: 'student@university.edu',
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.send,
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
                    label: 'Send restore code',
                    leadingIcon: Icons.send_rounded,
                    loading: _isLoading,
                    onPressed: _isLoading ? null : _onContinue,
                  ),
                ],
              ),
            ),
          ),
        ),

        // Reassurance note
        RiseIn(
          delay: const Duration(milliseconds: 200),
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return GlassSurface(
              radius: 20,
              padding: const EdgeInsets.all(14),
              sheen: true,
              sheenDelay: const Duration(milliseconds: 3200),
              interactive: true,
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: p.isDark
                          ? const Color(0x2E6E96FF)
                          : const Color(0xFFDCE6F2),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 17,
                      color: p.isDark
                          ? const Color(0xFFBCD0FF)
                          : const Color(0xFF24384F),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'We’ll send a 6-digit code. Your workspaces and '
                      'chats come back exactly as you left them.',
                      style: NexusText.small(p),
                    ),
                  ),
                ],
              ),
            );
          }),
        ),
      ],
    );
  }
}
