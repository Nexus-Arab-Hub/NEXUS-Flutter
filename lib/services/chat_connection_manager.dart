import 'dart:async';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';

/// Observable state of the chat WebSocket.
enum ChatConnectionState {
  /// No socket and no attempt scheduled (not started, or stopped).
  disconnected,

  /// First handshake in progress.
  connecting,

  /// Socket open.
  connected,

  /// The socket dropped or a handshake failed; a retry is in progress or
  /// scheduled with backoff.
  reconnecting,

  /// The device reports no network; retries are paused until it returns.
  offline,

  /// The session can't authenticate (no token / refresh rejected). Retries
  /// stop; the app's session-expiry flow takes over.
  authRequired,
}

/// Thrown by a connect attempt when retrying cannot help without a new
/// login (missing token, rejected refresh token, 401 with a fresh token).
class ChatAuthRequiredException implements Exception {
  final String message;

  ChatAuthRequiredException(this.message);

  @override
  String toString() => message;
}

/// Source of network-availability signals. A signal is only a hint to try
/// connecting — it does not prove the chat server is reachable.
abstract class ConnectivitySource {
  Future<bool> isOnline();

  Stream<bool> get onlineChanges;
}

/// [ConnectivitySource] backed by connectivity_plus.
class PluginConnectivitySource implements ConnectivitySource {
  final Connectivity _connectivity = Connectivity();

  static bool _online(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  @override
  Future<bool> isOnline() async =>
      _online(await _connectivity.checkConnectivity());

  @override
  Stream<bool> get onlineChanges =>
      _connectivity.onConnectivityChanged.map(_online);
}

/// Decides WHEN the chat socket should (re)connect.
///
/// One instance per signed-in session, owned by `ChatService.shared`, which
/// remains the only code that opens sockets (its connect() is single-flight).
///
/// Policy:
/// * connect when started, when the app returns to the foreground and when
///   the network comes back;
/// * after a drop or failed handshake retry with bounded exponential
///   backoff + jitter (≈1s → 30s), reset after a successful connect;
/// * no retries while offline or in the background — Android/iOS suspend
///   timers and sockets there, so recovery happens on resume instead;
/// * stop on [ChatAuthRequiredException] (no retry loop on a dead session).
class ChatConnectionManager with WidgetsBindingObserver {
  ChatConnectionManager({
    required this._connect,
    required this._isConnected,
    this._onResumedWhileConnected,
    this._closeForBackground,
    ConnectivitySource Function()? connectivityFactory,
    math.Random? random,
    this.baseDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 30),
    this.resumeSyncAfter = const Duration(seconds: 30),
    this.backgroundCloseAfter = const Duration(seconds: 5),
  })  : _connectivityFactory =
            connectivityFactory ?? (() => PluginConnectivitySource()),
        _random = random ?? math.Random();

  final Future<void> Function() _connect;
  final bool Function() _isConnected;
  final Future<void> Function()? _onResumedWhileConnected;

  /// Closes the socket on purpose (no reconnect) once the app has been in
  /// the background for [backgroundCloseAfter].
  final Future<void> Function()? _closeForBackground;
  final ConnectivitySource Function() _connectivityFactory;
  final math.Random _random;

  final Duration baseDelay;
  final Duration maxDelay;

  /// After a background stay at least this long, a still-open socket is
  /// caught up with a sync (frames may have been missed while suspended).
  final Duration resumeSyncAfter;

  /// How long a backgrounded app keeps its socket. Android freezes or kills
  /// background apps soon after, and the gateway keeps treating a frozen
  /// socket as connected until its read deadline (45 s): it writes the
  /// message into the dead socket and sends no push. Closing it first makes
  /// the backend push instead, and the push handler delivers in the
  /// background. Resume reconnects and catches up as before.
  final Duration backgroundCloseAfter;
  Timer? _backgroundCloseTimer;

  /// False while the app is in the background (after start()).
  bool get isForeground => _foreground;

  final ValueNotifier<ChatConnectionState> state =
      ValueNotifier(ChatConnectionState.disconnected);

  bool _started = false;
  bool _disposed = false;
  bool _online = true;
  bool _foreground = true;
  int _failures = 0;
  Timer? _retryTimer;
  Future<void>? _attempt;
  DateTime? _backgroundedAt;
  StreamSubscription<bool>? _connectivitySub;

  int get consecutiveFailures => _failures;

  bool get hasPendingRetry => _retryTimer?.isActive ?? false;

  /// Begins lifecycle + connectivity monitoring and connects. Idempotent.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);

    try {
      final source = _connectivityFactory();
      _connectivitySub = source.onlineChanges.listen(
        _onOnlineChanged,
        onError: (Object e) => _log('connectivity stream error: $e'),
      );
      _online = await source.isOnline();
    } catch (e) {
      // Unknown availability: assume online and let handshakes decide.
      _online = true;
      _log('connectivity unavailable ($e); assuming online');
    }

    await ensureConnected('start');
  }

  /// Connects now if appropriate. Never throws; failures schedule a retry.
  Future<void> ensureConnected(String reason) async {
    if (_disposed) return;
    if (_isConnected()) {
      _setState(ChatConnectionState.connected, reason);
      return;
    }
    if (state.value == ChatConnectionState.authRequired &&
        reason == 'backoff') {
      return;
    }
    if (!_online) {
      _cancelRetry();
      _setState(ChatConnectionState.offline, reason);
      return;
    }
    if (!_foreground) return;
    await _attemptNow(reason);
  }

  /// The open socket closed or errored (called by the socket owner).
  void handleConnectionLost(String reason) {
    if (_disposed) return;
    if (!_online) {
      _setState(ChatConnectionState.offline, reason);
      return;
    }
    _setState(ChatConnectionState.reconnecting, reason);
    if (!_foreground) return; // recover on resume
    _scheduleRetry(reason);
  }

  /// Cancels a scheduled retry (intentional disconnect).
  void cancelPendingRetry() {
    _cancelRetry();
    _failures = 0;
  }

  /// Stops all monitoring; the instance can't be restarted.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelRetry();
    _backgroundCloseTimer?.cancel();
    _backgroundCloseTimer = null;
    _connectivitySub?.cancel();
    _connectivitySub = null;
    if (_started) WidgetsBinding.instance.removeObserver(this);
    // The notifier is left undisposed: widgets may still unsubscribe later.
    _setState(ChatConnectionState.disconnected, 'disposed');
  }

  /// Delay before retry number [failures] (0-based): exponential, capped at
  /// [maxDelay], with "equal jitter" (between half and the full value) so
  /// many clients recovering together don't reconnect in lockstep.
  Duration delayForAttempt(int failures) {
    final exponent = math.min(failures, 16);
    final rawMs = baseDelay.inMilliseconds * math.pow(2, exponent);
    final cappedMs = math.min(rawMs.toDouble(), maxDelay.inMilliseconds.toDouble());
    final half = cappedMs / 2;
    return Duration(milliseconds: (half + _random.nextDouble() * half).round());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _log('app ${state.name}');
    switch (state) {
      case AppLifecycleState.resumed:
        _backgroundCloseTimer?.cancel();
        _backgroundCloseTimer = null;
        final wasBackground = !_foreground;
        _foreground = true;
        final backgroundedAt = _backgroundedAt;
        _backgroundedAt = null;
        if (!wasBackground) return;
        _failures = 0; // fresh start after the user returns
        if (_isConnected()) {
          final away = backgroundedAt == null
              ? Duration.zero
              : DateTime.now().difference(backgroundedAt);
          if (away >= resumeSyncAfter) {
            _log('resumed after ${away.inSeconds}s; catching up');
            unawaited(_runResumeSync());
          }
        }
        unawaited(ensureConnected('resume'));
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        if (_foreground) {
          _foreground = false;
          _backgroundedAt = DateTime.now();
          // Timers don't run reliably in the background; resume restarts.
          _cancelRetry();
        }
        if (state == AppLifecycleState.detached) {
          _backgroundCloseTimer?.cancel();
          _backgroundCloseTimer = null;
          unawaited(_closeBecauseBackgrounded());
        } else {
          _backgroundCloseTimer ??=
              Timer(backgroundCloseAfter, _closeBecauseBackgrounded);
        }
      case AppLifecycleState.inactive:
        break;
    }
  }

  Future<void> _closeBecauseBackgrounded() async {
    _backgroundCloseTimer = null;
    final close = _closeForBackground;
    if (_disposed || _foreground || close == null || !_isConnected()) return;
    _log('in the background for ${backgroundCloseAfter.inSeconds}s; '
        'closing the socket so new messages arrive by push');
    try {
      await close();
    } catch (e) {
      _log('background close failed: $e');
    }
    if (!_foreground) {
      _setState(ChatConnectionState.disconnected, 'backgrounded');
    }
  }

  Future<void> _runResumeSync() async {
    try {
      await _onResumedWhileConnected?.call();
    } catch (e) {
      _log('resume catch-up failed: $e');
    }
  }

  void _onOnlineChanged(bool online) {
    if (_disposed) return;
    final wasOnline = _online;
    _online = online;
    if (!online) {
      _cancelRetry();
      if (!_isConnected()) _setState(ChatConnectionState.offline, 'network lost');
      _log('network lost; retries paused');
      return;
    }
    if (!wasOnline) {
      _failures = 0;
      _log('network restored; reconnecting now');
      unawaited(ensureConnected('network restored'));
    }
  }

  Future<void> _attemptNow(String reason) {
    final inFlight = _attempt;
    if (inFlight != null) return inFlight;
    _cancelRetry();
    _setState(
      _failures == 0
          ? ChatConnectionState.connecting
          : ChatConnectionState.reconnecting,
      reason,
    );
    final attempt = _runAttempt(reason);
    _attempt = attempt;
    attempt.whenComplete(() {
      if (identical(_attempt, attempt)) _attempt = null;
    }).ignore();
    return attempt;
  }

  Future<void> _runAttempt(String reason) async {
    try {
      await _connect();
      if (_disposed) return;
      if (_failures > 0) _log('connected after $_failures failed attempt(s)');
      _failures = 0;
      _setState(ChatConnectionState.connected, reason);
    } on ChatAuthRequiredException catch (e) {
      if (_disposed) return;
      _cancelRetry();
      _setState(ChatConnectionState.authRequired, 'auth: $e');
    } catch (e) {
      if (_disposed) return;
      _failures++;
      _log('connect failed (#$_failures, $reason): $e');
      if (!_online) {
        _setState(ChatConnectionState.offline, 'connect failed offline');
        return;
      }
      _setState(ChatConnectionState.reconnecting, 'connect failed');
      if (_foreground) _scheduleRetry('connect failed');
    }
  }

  void _scheduleRetry(String reason) {
    // One pending retry at most; an attempt that starts while another is in
    // flight joins it (see _attemptNow), so retries never overlap.
    if (_disposed || hasPendingRetry) return;
    final delay = delayForAttempt(_failures);
    _log('retry in ${delay.inMilliseconds}ms ($reason)');
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      unawaited(ensureConnected('backoff'));
    });
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _setState(ChatConnectionState next, String reason) {
    if (_disposed && next != ChatConnectionState.disconnected) return;
    if (state.value == next) return;
    _log('${state.value.name} -> ${next.name} ($reason)');
    state.value = next;
  }

  void _log(String message) => debugPrint('CHAT_CONN: $message');
}
