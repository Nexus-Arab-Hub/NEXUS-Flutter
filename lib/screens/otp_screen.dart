import 'dart:async';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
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

  // UI feedback state (presentation only).
  String? _validationError;
  String? _apiError;
  OtpVisualState _otpState = OtpVisualState.normal;
  int _shake = 0;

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

    if (_validationError != null ||
        _apiError != null ||
        _otpState != OtpVisualState.normal) {
      setState(() {
        _validationError = null;
        _apiError = null;
        _otpState = OtpVisualState.normal;
      });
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
      setState(() {
        _validationError = 'Please enter the 6-digit verification code.';
        _otpState = OtpVisualState.error;
        _shake++;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _validationError = null;
      _apiError = null;
    });

    try {
      await _authService.verifyOtp(
        email: widget.email,
        otp: otp,
      );

      if (!mounted) return;

      // OTP verified successfully.
      // Tokens are available here for future authenticated API calls.
      debugPrint('Access token received.');
      debugPrint('Refresh token received.');

      // Boxes turn green for a moment before the app opens.
      setState(() => _otpState = OtpVisualState.success);
      await Future<void>.delayed(const Duration(milliseconds: 380));
      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        nexusEnterAppRoute((context) => const MainLayout()),
        (route) => false,
      );
    } on AuthServiceException catch (e) {
      if (!mounted) return;

      setState(() {
        _apiError = e.message;
        _otpState = OtpVisualState.error;
        _shake++;
      });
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
    return NexusOtpPage(
      titleFirst: 'Verify your',
      titleSecond: 'email.',
      destination: widget.email,
      controllers: _controllers,
      focusNodes: _focusNodes,
      onOtpChanged: _onOtpChanged,
      isLoading: _isLoading,
      onBack: () => Navigator.pop(context),
      actionLabel: 'Verify code',
      actionIcon: Icons.verified_user_outlined,
      onAction: _onVerify,
      remainingSeconds: _remainingSeconds,
      formattedTime: _formattedTime,
      onResend: _onResend,
      validationError: _validationError,
      apiError: _apiError,
      otpState: _otpState,
      shakeTrigger: _shake,
    );
  }
}
