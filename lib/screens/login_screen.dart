import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'otp_screen.dart';
import 'restore_account_screen.dart';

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
        _emailError = 'Please enter your email.';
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
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF7A1426).withValues(alpha: .18),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Image.asset(
                    'assets/images/logo.jpeg',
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
                      Text('Nexus', style: NexusText.title(p)),
                      Text('Academic System', style: NexusText.cap(p)),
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
                  const NexusHeadline(
                    first: 'Welcome',
                    second: 'back.',
                    size: 40,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Sign in with your university credentials',
                    style: NexusText.body(p),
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
                    icon: Icons.mail_outline_rounded,
                    hintText: 'student@university.edu',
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
                    label: 'Continue',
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
                Text('Deactivated by mistake? ', style: NexusText.small(p)),
                InkWell(
                  onTap: _openRestore,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    child: Text(
                      'Restore my account',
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
