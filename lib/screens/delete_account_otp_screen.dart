import 'dart:async';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'login_screen.dart';
import '../l10n/l10n.dart';
import '../utils/user_messages.dart';

class DeleteAccountOtpScreen extends StatefulWidget {
  final String? email;
  final String? phone;

  const DeleteAccountOtpScreen({
    super.key,
    this.email,
    this.phone,
  });

  @override
  State<DeleteAccountOtpScreen> createState() =>
      _DeleteAccountOtpScreenState();
}

class _DeleteAccountOtpScreenState extends State<DeleteAccountOtpScreen> {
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

  // ------------------------------------------------------------
  // DISPLAY TARGET (email or phone, whichever was provided)
  // ------------------------------------------------------------

  String get _destination => widget.email ?? widget.phone ?? '';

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
  // VERIFY OTP (CONFIRM DELETE)
  // ------------------------------------------------------------

  Future<void> _onVerify() async {
    final otp = _otp;

    if (otp.length != 6) {
      setState(() {
        _validationError = context.l10n.enterSixDigitCode;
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
      await _authService.verifyDeleteOtp(
        email: widget.email,
        phone: widget.phone,
        otp: otp,
      );

      if (!mounted) return;

      // Account deleted + local tokens cleared inside verifyDeleteOtp().
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.yourAccountHasBeenDeleted),
        ),
      );

      Navigator.of(context).pushAndRemoveUntil(
        nexusEnterAppRoute((context) => const LoginScreen()),
        (route) => false,
      );
    } on AuthServiceException catch (e) {
      if (!mounted) return;

      setState(() {
        _apiError = authErrorMessage(e, context.l10n);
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
      titleFirst: context.l10n.confirmDeletionTitle,
      titleSecond: '',
      danger: true,
      warning: context.l10n.confirmingThisCodeWillPermanentlyDelete,
      destination: _destination,
      controllers: _controllers,
      focusNodes: _focusNodes,
      onOtpChanged: _onOtpChanged,
      isLoading: _isLoading,
      onBack: () => Navigator.pop(context),
      actionLabel: context.l10n.confirmDeletion,
      actionIcon: Icons.delete_outline_rounded,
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
