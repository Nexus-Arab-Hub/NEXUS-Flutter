import 'dart:async';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import 'main_layout.dart';

class OtpScreen extends StatefulWidget {
  final String email;

  const OtpScreen({
    super.key,
    required this.email,
  });

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final List<TextEditingController> _controllers =
      List.generate(6, (_) => TextEditingController());

  final List<FocusNode> _focusNodes =
      List.generate(6, (_) => FocusNode());

  final AuthService _authService = AuthService();

  Timer? _timer;

  int _remainingSeconds = 60;

  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();

    for (final controller in _controllers) {
      controller.dispose();
    }

    for (final node in _focusNodes) {
      node.dispose();
    }

    _authService.dispose();

    super.dispose();
  }

  // ------------------------------------------------------------
  // OTP INPUT
  // ------------------------------------------------------------

  void _onOtpChanged(String value, int index) {
    if (value.length == 1 && index < 5) {
      _focusNodes[index + 1].requestFocus();
    }

    if (value.isEmpty && index > 0) {
      _focusNodes[index - 1].requestFocus();
    }
  }

  // ------------------------------------------------------------
  // TIMER
  // ------------------------------------------------------------

  void _startTimer() {
    _timer?.cancel();

    setState(() {
      _remainingSeconds = 60;
    });

    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }

        if (_remainingSeconds == 0) {
          timer.cancel();
        } else {
          setState(() {
            _remainingSeconds--;
          });
        }
      },
    );
  }

  String get _formattedTime {
    final seconds = _remainingSeconds.toString().padLeft(2, '0');
    return '00:$seconds';
  }

  // ------------------------------------------------------------
  // GET OTP
  // ------------------------------------------------------------

  String get _otp {
    return _controllers.map((controller) => controller.text).join();
  }

  // ------------------------------------------------------------
  // VERIFY OTP
  // ------------------------------------------------------------

  Future<void> _onVerify() async {
    final otp = _otp;

    if (otp.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please enter the 6-digit verification code.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final tokens = await _authService.verifyOtp(
        email: widget.email,
        otp: otp,
      );

      if (!mounted) return;

      // OTP verified successfully.
      // Tokens are available here for future authenticated API calls.
      debugPrint('Access token received.');
      debugPrint('Refresh token received.');

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (context) => const MainLayout(),
        ),
        (route) => false,
      );
    } on AuthServiceException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  // ------------------------------------------------------------
  // RESEND
  // ------------------------------------------------------------

void _onResend() {
  if (_remainingSeconds > 0 || _isLoading) {
    return;
  }

  Navigator.pop(context);
}
  // ------------------------------------------------------------
  // BUILD
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFFFBE7E9),
              Color(0xFFFAF9FC),
            ],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 32,
            ),
            child: Column(
              children: [
                const SizedBox(height: 12),

                // ------------------------------------------------
                // BACK BUTTON
                // ------------------------------------------------

                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    onPressed: _isLoading
                        ? null
                        : () {
                            Navigator.pop(context);
                          },
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Color(0xFF1A1C1E),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // ------------------------------------------------
                // LOGO
                // ------------------------------------------------

                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(14),
                  child: Image.asset(
                    'assets/images/logo.jpeg',
                    fit: BoxFit.contain,
                    errorBuilder: (
                      context,
                      error,
                      stackTrace,
                    ) {
                      return const Icon(
                        Icons.shield_outlined,
                        color: Color(0xFF7D0418),
                        size: 40,
                      );
                    },
                  ),
                ),

                const SizedBox(height: 28),

                // ------------------------------------------------
                // TITLE
                // ------------------------------------------------

                const Text(
                  'Verify Your Email',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A1C1E),
                  ),
                ),

                const SizedBox(height: 8),

                const Text(
                  'Enter the 6-digit verification code',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Color(0xFF556066),
                  ),
                ),

                const SizedBox(height: 6),

                const Text(
                  'we sent to',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Color(0xFF556066),
                  ),
                ),

                const SizedBox(height: 6),

                // ------------------------------------------------
                // EMAIL
                // ------------------------------------------------

                Text(
                  widget.email,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF7D0418),
                  ),
                ),

                const SizedBox(height: 32),

                // ------------------------------------------------
                // WHITE CARD
                // ------------------------------------------------

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ------------------------------------------
                      // LABEL
                      // ------------------------------------------

                      const Text(
                        'VERIFICATION CODE',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF556066),
                          letterSpacing: 0.6,
                        ),
                      ),

                      const SizedBox(height: 14),

                      // ------------------------------------------
                      // OTP BOXES
                      // ------------------------------------------

                      Row(
                        mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                        children: List.generate(
                          6,
                          (index) => SizedBox(
                            width: 42,
                            height: 54,
                            child: TextField(
                              controller: _controllers[index],
                              focusNode: _focusNodes[index],
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              maxLength: 1,
                              enabled: !_isLoading,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1A1C1E),
                              ),
                              decoration: InputDecoration(
                                counterText: '',
                                filled: true,
                                fillColor:
                                    const Color(0xFFF4F3F6),
                                contentPadding: EdgeInsets.zero,
                                border: OutlineInputBorder(
                                  borderRadius:
                                      BorderRadius.circular(14),
                                  borderSide: BorderSide.none,
                                ),
                                focusedBorder:
                                    OutlineInputBorder(
                                  borderRadius:
                                      BorderRadius.circular(14),
                                  borderSide:
                                      const BorderSide(
                                    color: Color(0xFF7D0418),
                                    width: 1.5,
                                  ),
                                ),
                              ),
                              onChanged: (value) {
                                _onOtpChanged(value, index);
                              },
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 24),

                      // ------------------------------------------
                      // VERIFY BUTTON
                      // ------------------------------------------

                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed:
                              _isLoading ? null : _onVerify,
                          style: ElevatedButton.styleFrom(
                            backgroundColor:
                                const Color(0xFF7D0418),
                            foregroundColor: Colors.white,
                            disabledBackgroundColor:
                                const Color(0xFFB88A92),
                            padding:
                                const EdgeInsets.symmetric(
                              vertical: 16,
                            ),
                            shape:
                                RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                          child: _isLoading
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child:
                                      CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      'Verify Code',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight:
                                            FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Icon(
                                      Icons
                                          .arrow_forward_rounded,
                                      size: 18,
                                    ),
                                  ],
                                ),
                        ),
                      ),

                      const SizedBox(height: 24),

                      // ------------------------------------------
                      // RESEND SECTION
                      // ------------------------------------------

                      Center(
                        child: Column(
                          children: [
                            const Text(
                              "Didn't receive the code?",
                              style: TextStyle(
                                fontSize: 13,
                                color: Color(0xFF556066),
                              ),
                            ),

                            const SizedBox(height: 8),

                            if (_remainingSeconds > 0)
                              Text(
                                'Resend code in $_formattedTime',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF9AA1A6),
                                ),
                              )
                            else
                              TextButton(
                                onPressed:
                                    _isLoading ? null : _onResend,
                                child: const Text(
                                  'Resend Code',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight:
                                        FontWeight.w600,
                                    color: Color(0xFF7D0418),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),

                // ------------------------------------------------
                // FOOTER
                // ------------------------------------------------

                Row(
                  mainAxisAlignment:
                      MainAxisAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () {},
                      child: const Text(
                        'Help & Support',
                        style: TextStyle(
                          color: Color(0xFF556066),
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const Text(
                      '·',
                      style: TextStyle(
                        color: Color(0xFF9AA1A6),
                      ),
                    ),
                    TextButton(
                      onPressed: () {},
                      child: const Text(
                        'Privacy Policy',
                        style: TextStyle(
                          color: Color(0xFF556066),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}