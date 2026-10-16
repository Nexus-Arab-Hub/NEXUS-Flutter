import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local_storage/daos/workspace_asset_cache_dao.dart';
import '../services/auth_session.dart';
import '../services/token_storage.dart';
import 'login_screen.dart';
import 'main_layout.dart';

/// Decides where to send the user on app launch:
/// - No tokens at all → LoginScreen
/// - Valid (non-expired) access token → MainLayout directly
/// - Expired access token but a refresh token exists → try to
///   silently refresh:
///   - success → MainLayout
///   - transient failure (offline, timeout, 5xx) → MainLayout anyway; the
///     tokens are kept and the next API call refreshes once reachable, so
///     the offline-first chat cache stays usable
///   - session definitively over (refresh token rejected) → LoginScreen
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    this.authSession,
    this.appBuilder,
    this.loginBuilder,
  });

  /// Defaults to [AuthSession.instance].
  final AuthSession? authSession;

  /// Destination overrides (used by tests to avoid booting the full app).
  final WidgetBuilder? appBuilder;
  final WidgetBuilder? loginBuilder;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final TokenStorage _tokenStorage = TokenStorage();

  AuthSession get _authSession => widget.authSession ?? AuthSession.instance;

  @override
  void initState() {
    super.initState();
    _resolveSession();
  }

  Future<void> _resolveSession() async {
    // --------------------------------------------------------
    // 1. No access token at all -> straight to login.
    // --------------------------------------------------------

    final accessToken = await _tokenStorage.getAccessToken();

    if (accessToken == null || accessToken.isEmpty) {
      _goToLogin();
      return;
    }

    // --------------------------------------------------------
    // 2. Access token still valid -> go straight into the app.
    // --------------------------------------------------------

    final isExpired = await _tokenStorage.isAccessTokenExpired();

    if (!isExpired) {
      _goToApp();
      return;
    }

    // --------------------------------------------------------
    // 3. Access token expired -> try to refresh silently.
    // --------------------------------------------------------

    final result = await _authSession.refresh();
    if (!mounted) return;

    switch (result) {
      case RefreshResult.refreshed:
        _goToApp();
      case RefreshResult.temporaryFailure:
        // Offline or the auth service is briefly down: the session is still
        // valid, so enter the app instead of forcing a re-login.
        _goToApp();
      case RefreshResult.sessionExpired:
        // Refresh token missing/invalid/expired -> user must log in
        // again. Tokens were already cleared inside refreshToken().
        _goToLogin();
    }
  }

  void _goToApp() {
    if (!mounted) return;

    _runPeriodicCleanup();

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: widget.appBuilder ?? (context) => const MainLayout(),
      ),
    );
  }

  Future<void> _runPeriodicCleanup() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastRunMs = prefs.getInt('last_workspace_asset_cleanup') ?? 0;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (nowMs - lastRunMs > 24 * 60 * 60 * 1000) {
        const dao = WorkspaceAssetCacheDao();
        await dao.cleanupExpiredWorkspaceAssets();
        await prefs.setInt('last_workspace_asset_cleanup', nowMs);
      }
    } catch (e) {
      debugPrint('PERIODIC ASSET CLEANUP ERROR: $e');
    }
  }

  void _goToLogin() {
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: widget.loginBuilder ?? (context) => const LoginScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Simple splash/loading state shown briefly while we resolve
    // the session in the background.
    return const Scaffold(
      backgroundColor: Color(0xFFFAF9FC),
      body: Center(
        child: CircularProgressIndicator(
          color: Color(0xFF7D0418),
        ),
      ),
    );
  }
}