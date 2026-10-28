import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local_storage/daos/workspace_asset_cache_dao.dart';
import '../services/auth_session.dart';
import '../services/token_storage.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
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

  /// The splash stays at least this long so its intro can be seen
  /// (the session check itself is unchanged).
  static const Duration _minSplash = Duration(milliseconds: 1400);
  final DateTime _shownAt = DateTime.now();

  Future<void> _waitForSplash() async {
    final left = _minSplash - DateTime.now().difference(_shownAt);
    if (left > Duration.zero) await Future<void>.delayed(left);
  }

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

  Future<void> _goToApp() async {
    await _waitForSplash();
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

  Future<void> _goToLogin() async {
    await _waitForSplash();
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: widget.loginBuilder ?? (context) => const LoginScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Splash shown while the session is resolved in the background.
    return const Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(child: _NexusSplash()),
    );
  }
}

/// Creative splash: the logo in a glass tile with a turning colour ring,
/// study icons orbiting around it, "NEXUS" rising letter by letter and a
/// soft loading pill.
class _NexusSplash extends StatelessWidget {
  const _NexusSplash();

  static const List<IconData> _orbitIcons = [
    Icons.menu_book_rounded,
    Icons.chat_bubble_rounded,
    Icons.lightbulb_rounded,
    Icons.school_rounded,
    Icons.assignment_turned_in_rounded,
    Icons.campaign_rounded,
  ];

  static const List<Color> _orbitColors = [
    Color(0xFFE0466A),
    Color(0xFF5B8DEF),
    Color(0xFFF2A93B),
    Color(0xFF7A1426),
    Color(0xFF2F9E6B),
    Color(0xFFFF7A59),
  ];

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return SafeArea(
      child: Column(
        children: [
          const Spacer(flex: 3),
          SizedBox(
            width: 270,
            height: 270,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // faint orbit path
                Container(
                  width: 236,
                  height: 236,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: p.ink3.withValues(alpha: .18),
                      width: 1.2,
                    ),
                  ),
                ),
                // icons travelling on the orbit
                LoopAnimation(
                  duration: const Duration(seconds: 18),
                  builder: (context, t, _) => Stack(
                    alignment: Alignment.center,
                    children: [
                      for (var i = 0; i < _orbitIcons.length; i++)
                        Transform.translate(
                          offset: Offset(
                            math.cos(t * 2 * math.pi +
                                    i * 2 * math.pi / _orbitIcons.length) *
                                118,
                            math.sin(t * 2 * math.pi +
                                    i * 2 * math.pi / _orbitIcons.length) *
                                118,
                          ),
                          child: RiseIn(
                            delay: Duration(milliseconds: 250 + i * 90),
                            offsetY: 0,
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _orbitColors[i],
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: .85),
                                  width: 2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: _orbitColors[i]
                                        .withValues(alpha: .35),
                                    blurRadius: 14,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: Icon(
                                _orbitIcons[i],
                                color: Colors.white,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // pulse behind the logo
                PulseRings(
                  color: p.primary,
                  radius: 44,
                  child: const SizedBox(width: 120, height: 120),
                ),
                // logo in a glass squircle with a turning colour ring
                RiseIn(
                  offsetY: 24,
                  child: SizedBox(
                    width: 132,
                    height: 132,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: LoopAnimation(
                            duration: const Duration(seconds: 6),
                            builder: (context, t, _) => Transform.rotate(
                              angle: t * 2 * math.pi,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(44),
                                  gradient: const SweepGradient(
                                    colors: [
                                      Color(0xFFE0466A),
                                      Color(0xFFF2A93B),
                                      Color(0xFF5B8DEF),
                                      Color(0xFF7A1426),
                                      Color(0xFFE0466A),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Container(
                          width: 122,
                          height: 122,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: p.ground,
                            borderRadius: BorderRadius.circular(40),
                          ),
                          child: GlassSurface(
                            radius: 34,
                            padding: const EdgeInsets.all(12),
                            sheen: true,
                            sheenForce: true,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(22),
                              child: Image.asset(
                                'assets/images/logo.jpeg',
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Icon(
                                  Icons.hub_rounded,
                                  size: 48,
                                  color: p.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          // NEXUS rising letter by letter
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 5; i++)
                RiseIn(
                  delay: Duration(milliseconds: 380 + i * 90),
                  offsetY: 22,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: ShimmerText(
                      'NEXUS'[i],
                      color: p.isDark ? const Color(0xFFF7B6C4) : p.primary,
                      style: const TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2,
                        height: 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          RiseIn(
            delay: const Duration(milliseconds: 900),
            offsetY: 10,
            child: Text(
              'Learn · Share · Grow together',
              style: NexusText.small(p).copyWith(
                fontWeight: FontWeight.w600,
                letterSpacing: .3,
              ),
            ),
          ),
          const Spacer(flex: 3),
          RiseIn(
            delay: const Duration(milliseconds: 1000),
            offsetY: 10,
            child: GlassSurface(
              radius: 999,
              padding: const EdgeInsets.fromLTRB(14, 10, 18, 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: p.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Getting things ready…',
                    style: NexusText.cap(p).copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 36),
        ],
      ),
    );
  }
}
