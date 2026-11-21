import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/auth_service.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'main_layout.dart';

class OtpScreen extends StatefulWidget {
  final String email;

  /// Defaults to a new [AuthService] owned by the screen (tests pass one).
  final AuthService? authService;

  /// Where a verified user goes; defaults to the app ([MainLayout]).
  final WidgetBuilder? appBuilder;

  /// Current time; tests pass a controllable clock.
  final DateTime Function()? now;

  const OtpScreen({
    super.key,
    required this.email,
    this.authService,
    this.appBuilder,
    this.now,
  });

  /// Digits in a code (the backend's six-digit OTP).
  static const int codeLength = 6;

  /// How long a sent code is valid on the server (auth-service keeps OTP
  /// transactions for 5 minutes). The server answers a wrong and an
  /// expired code the same way, so this only decides the wording.
  static const Duration codeLifetime = Duration(minutes: 5);

  /// Wait before "Resend code" is offered again.
  static const int resendCooldownSeconds = 60;

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  static const _clipboard = MethodChannel('nexus/otp_clipboard');
  static final _clipboardCode = RegExp(r'^[0-9]{6}$');

  AppLifecycleListener? _clipboardLifecycle;
  Timer? _clipboardExpiry;
  int _clipboardCheck = 0;
  bool _canPasteCode = false;

  final List<TextEditingController> _controllers =
      List.generate(OtpScreen.codeLength, (_) => TextEditingController());

  final List<FocusNode> _focusNodes =
      List.generate(OtpScreen.codeLength, (_) => FocusNode());

  late final AuthService _authService = widget.authService ?? AuthService();

  DateTime _now() => (widget.now ?? DateTime.now)();

  Timer? _timer;

  int _remainingSeconds = OtpScreen.resendCooldownSeconds;

  /// A verification request is in flight (one at a time).
  bool _isLoading = false;

  /// A new code is being requested (one at a time).
  bool _isResending = false;

  /// Verified: navigation has started and must not happen twice.
  bool _navigated = false;

  /// When the code being entered was sent (screen opened or resent).
  late DateTime _codeSentAt;

  /// The code the server just rejected: not auto-submitted again unchanged
  /// (the Verify button can still retry it, e.g. after a network error).
  String? _lastFailedCode;

  /// Rate limited by the server until then.
  DateTime? _retryAllowedAt;

  // UI feedback state (presentation only).
  String? _validationError;
  String? _apiError;
  String? _infoMessage;
  OtpVisualState _otpState = OtpVisualState.normal;
  int _shake = 0;

  @override
  void initState() {
    super.initState();
    _codeSentAt = _now();
    _startTimer();
    if (defaultTargetPlatform == TargetPlatform.android) {
      _clipboardLifecycle = AppLifecycleListener(onResume: _refreshClipboard);
      _clipboard.setMethodCallHandler((call) async {
        if (call.method == 'changed') _refreshClipboard();
      });
    }
    // Ready to type (or autofill) as soon as the screen is up.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refreshClipboard();
      _focusNodes.first.requestFocus();
    });
  }

  @override
  void dispose() {
    if (_clipboardLifecycle != null) _clipboard.setMethodCallHandler(null);
    _clipboardLifecycle?.dispose();
    _clipboardExpiry?.cancel();
    _timer?.cancel();

    for (final controller in _controllers) {
      controller.dispose();
    }

    for (final node in _focusNodes) {
      node.dispose();
    }

    if (widget.authService == null) _authService.dispose();

    super.dispose();
  }

  // ------------------------------------------------------------
  // OTP INPUT
  // ------------------------------------------------------------

  void _onOtpChanged(String value, int index) {
    if (value.length == 1 && index < OtpScreen.codeLength - 1) {
      _focusNodes[index + 1].requestFocus();
    }

    if (value.isEmpty && index > 0) {
      _focusNodes[index - 1].requestFocus();
    }

    if (_validationError != null ||
        _apiError != null ||
        _infoMessage != null ||
        _otpState != OtpVisualState.normal) {
      setState(() {
        _validationError = null;
        _apiError = null;
        _infoMessage = null;
        _otpState = OtpVisualState.normal;
      });
    }
  }

  /// The last digit was entered (typed, pasted or autofilled): verify
  /// without waiting for a tap. Never while a request is running, after
  /// success, or for the very code that was just rejected.
  void _onOtpCompleted(String code) {
    if (_isLoading || _isResending || _navigated) return;
    if (code.length != OtpScreen.codeLength) return;
    if (code == _lastFailedCode) return;
    if (_retryWait != null) return;
    unawaited(_verify(code));
  }

  Future<String?> _readClipboard() async {
    final requestTime = _codeSentAt;
    if (_now().difference(requestTime) >= OtpScreen.codeLifetime) return null;
    try {
      final code = await _clipboard.invokeMethod<String>('readCode', {
        'since': requestTime.millisecondsSinceEpoch,
      });
      if (!mounted ||
          requestTime != _codeSentAt ||
          _now().difference(requestTime) >= OtpScreen.codeLifetime) {
        return null;
      }
      return code != null && _clipboardCode.hasMatch(code) ? code : null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> _refreshClipboard() async {
    if (_clipboardLifecycle == null ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final check = ++_clipboardCheck;
    final available = await _readClipboard() != null;
    if (!mounted || check != _clipboardCheck) return;
    _clipboardExpiry?.cancel();
    if (_canPasteCode != available) setState(() => _canPasteCode = available);
    if (available) {
      _clipboardExpiry = Timer(
        _codeSentAt.add(OtpScreen.codeLifetime).difference(_now()),
        _refreshClipboard,
      );
    }
  }

  Future<void> _pasteClipboardCode() async {
    final code = await _readClipboard();
    if (!mounted || _isLoading || _isResending || _navigated) return;
    if (code == null) {
      _refreshClipboard();
      return;
    }
    for (var index = 0; index < _controllers.length; index++) {
      _controllers[index].text = code[index];
    }
    _onOtpCompleted(code);
  }

  // ------------------------------------------------------------
  // TIMER
  // ------------------------------------------------------------

  void _startTimer({int seconds = OtpScreen.resendCooldownSeconds}) {
    _timer?.cancel();

    setState(() {
      _remainingSeconds = seconds;
    });

    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }

        if (_remainingSeconds <= 0) {
          timer.cancel();
        } else {
          setState(() {
            _remainingSeconds--;
          });
        }
      },
    );
  }

  /// Offer "Resend code" now (the code expired or was locked).
  void _allowResendNow() {
    _timer?.cancel();
    _remainingSeconds = 0;
  }

  String get _formattedTime {
    final minutes = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_remainingSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  // ------------------------------------------------------------
  // GET OTP
  // ------------------------------------------------------------

  String get _otp {
    return _controllers.map((controller) => controller.text).join();
  }

  Duration? get _retryWait {
    final until = _retryAllowedAt;
    if (until == null) return null;
    final left = until.difference(_now());
    if (left <= Duration.zero) {
      _retryAllowedAt = null;
      return null;
    }
    return left;
  }

  String _waitText(Duration wait) {
    final s = (wait.inMilliseconds / 1000).ceil();
    return s >= 60 ? '${(s / 60).ceil()} min' : '$s s';
  }

  /// A clear message for a failed verify (or resend). Classified only from
  /// what the server actually says: status, Retry-After and its own error
  /// texts; anything else shows the server's message as before.
  String _describe(AuthServiceException e, {required bool resend}) {
    if (e.isConnectionError) {
      return "Couldn't reach the server. Check your connection and try "
          'again.';
    }
    if (e.statusCode == 429) {
      final wait = e.retryAfter;
      if (wait != null && wait > Duration.zero) {
        _retryAllowedAt = _now().add(wait);
        return 'Too many attempts. You can try again in ${_waitText(wait)}.';
      }
      return 'Too many attempts. Please wait a moment and try again.';
    }
    final text = e.message.toLowerCase();
    if (!resend &&
        (text.contains('otp transaction not found') ||
            text.contains('invalid otp'))) {
      final expired = _now().difference(_codeSentAt) >=
          OtpScreen.codeLifetime;
      if (expired) {
        _allowResendNow();
        return 'This code has expired. Request a new one below.';
      }
      return "That code isn't right. Check it and try again.";
    }
    if (text.contains('max attempts')) {
      _allowResendNow();
      return 'Too many incorrect attempts. Request a new code below.';
    }
    if (text.contains('resend cooldown')) {
      return 'Please wait a little before requesting another code.';
    }
    if ((e.statusCode ?? 0) >= 500) {
      return 'Something went wrong on our side. Please try again in a '
          'moment.';
    }
    return e.message;
  }

  // ------------------------------------------------------------
  // VERIFY OTP
  // ------------------------------------------------------------

  /// The Verify button: also retries a code that failed (e.g. offline).
  Future<void> _onVerify() async {
    final otp = _otp;

    if (otp.length != OtpScreen.codeLength) {
      setState(() {
        _validationError = 'Please enter the 6-digit verification code.';
        _otpState = OtpVisualState.error;
        _shake++;
      });
      return;
    }

    await _verify(otp);
  }

  Future<void> _verify(String otp) async {
    // One request at a time; nothing after success.
    if (_isLoading || _navigated) return;

    final wait = _retryWait;
    if (wait != null) {
      setState(() {
        _apiError =
            'Too many attempts. You can try again in ${_waitText(wait)}.';
        _otpState = OtpVisualState.error;
        _shake++;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _validationError = null;
      _apiError = null;
      _infoMessage = null;
      _otpState = OtpVisualState.verifying;
    });

    try {
      await _authService.verifyOtp(
        email: widget.email,
        otp: otp,
      );

      if (!mounted) return;

      _navigated = true;

      // Boxes turn green for a moment before the app opens.
      setState(() => _otpState = OtpVisualState.success);
      await Future<void>.delayed(const Duration(milliseconds: 380));
      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        nexusEnterAppRoute(widget.appBuilder ?? (context) => const MainLayout()),
        (route) => false,
      );
    } on AuthServiceException catch (e) {
      if (!mounted) return;

      _lastFailedCode = otp;
      setState(() {
        _apiError = _describe(e, resend: false);
        _otpState = OtpVisualState.error;
        _shake++;
      });
      // Ready to correct: back to the last box (keyboard stays up).
      _focusNodes.last.requestFocus();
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

  /// Requests a new code with the same call the sign-in screen uses to send
  /// it (POST /auth/login), right here instead of going back.
  Future<void> _onResend() async {
    if (_remainingSeconds > 0 || _isLoading || _isResending || _navigated) {
      return;
    }

    setState(() {
      _isResending = true;
      _validationError = null;
      _apiError = null;
      _infoMessage = null;
    });

    try {
      await _authService.login(email: widget.email);
      if (!mounted) return;

      for (final controller in _controllers) {
        controller.clear();
      }
      _lastFailedCode = null;
      _codeSentAt = _now();
      setState(() {
        _otpState = OtpVisualState.normal;
        _infoMessage = 'A new code was sent to ${widget.email}.';
        _canPasteCode = false;
      });
      _refreshClipboard();
      _startTimer();
      _focusNodes.first.requestFocus();
    } on AuthServiceException catch (e) {
      if (!mounted) return;
      final message = _describe(e, resend: true);
      setState(() => _apiError = message);
      // The server's own wait, shown as the resend countdown.
      final wait = e.retryAfter;
      if (e.statusCode == 429 && wait != null && wait > Duration.zero) {
        _startTimer(seconds: (wait.inMilliseconds / 1000).ceil());
      }
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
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
      onOtpCompleted: _onOtpCompleted,
      onPasteCode: _canPasteCode && !_isLoading && !_isResending
          ? _pasteClipboardCode
          : null,
      autofillHint: Theme.of(context).platform == TargetPlatform.android
          ? 'emailOTPCode'
          : null,
      isLoading: _isLoading,
      isResending: _isResending,
      onBack: () => Navigator.pop(context),
      actionLabel: 'Verify code',
      actionIcon: Icons.verified_user_outlined,
      onAction: _onVerify,
      remainingSeconds: _remainingSeconds,
      formattedTime: _formattedTime,
      onResend: _onResend,
      validationError: _validationError,
      apiError: _apiError,
      infoMessage: _infoMessage,
      otpState: _otpState,
      shakeTrigger: _shake,
    );
  }
}
