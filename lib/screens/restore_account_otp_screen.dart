import 'dart:async';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'main_layout.dart';
import '../l10n/l10n.dart';
import '../utils/user_messages.dart';

class RestoreAccountOtpScreen extends StatefulWidget {
  final String email;

  const RestoreAccountOtpScreen({
    super.key,
    required this.email,
  });

  @override
  State<RestoreAccountOtpScreen> createState() =>
      _RestoreAccountOtpScreenState();
}

class _RestoreAccountOtpScreenState extends State<RestoreAccountOtpScreen> {
  final List<TextEditingController> _controllers =
      List.generate(6, (_) => TextEditingController());

  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());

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

  String get _otp {
    return _controllers.map((controller) => controller.text).join();
  }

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
      await _authService.verifyRestoreOtp(
        email: widget.email,
        otp: otp,
      );

      if (!mounted) return;

      setState(() => _otpState = OtpVisualState.success);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.accountRestoredSuccessfully)),
      );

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

  void _onResend() {
    if (_remainingSeconds > 0 || _isLoading) {
      return;
    }

    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return NexusOtpPage(
      titleFirst: context.l10n.confirmRestoreTitle,
      titleSecond: '',
      destination: widget.email,
      controllers: _controllers,
      focusNodes: _focusNodes,
      onOtpChanged: _onOtpChanged,
      isLoading: _isLoading,
      onBack: () => Navigator.pop(context),
      actionLabel: context.l10n.confirmRestore,
      actionIcon: Icons.restore_rounded,
      onAction: _onVerify,
      remainingSeconds: _remainingSeconds,
      formattedTime: _formattedTime,
      onResend: _onResend,
      validationError: _validationError,
      apiError: _apiError,
      otpState: _otpState,
      shakeTrigger: _shake,
      // The original restore-code screen had no footer.
      showFooter: false,
    );
  }
}
