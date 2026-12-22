import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local_storage/daos/workspace_asset_cache_dao.dart';
import '../services/auth_session.dart';
import '../services/token_storage.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import 'login_screen.dart';
import 'main_layout.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';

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

  /// How long the logo may wait for a token refresh. A slow or unreachable
  /// server used to keep the app on the splash for the whole request
  /// timeout; after this the app opens and the refresh finishes behind it
  /// (every request shares that one refresh, and the shell goes back to
  /// login if it ends the session).
  static const refreshWaitOnLaunch = Duration(seconds: 3);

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
    try {
      await _resolveSessionOrThrow();
    } catch (e) {
      // Unreadable secure storage or similar: never stay on the splash.
      debugPrint('AUTH_GATE: could not resolve the session: $e');
      if (mounted) _goToLogin();
    }
  }

  Future<void> _resolveSessionOrThrow() async {
    // --------------------------------------------------------
    // 1. No access token at all -> straight to login.
    // --------------------------------------------------------

    final accessToken = await _tokenStorage.getAccessToken();
    if (!mounted) return;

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

    final result = await _authSession.refresh().timeout(
      AuthGate.refreshWaitOnLaunch,
      onTimeout: () => RefreshResult.temporaryFailure,
    );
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
      // expand: the splash is a Column, only as wide as its widest child.
      // Without it the background covered just that strip of the screen
      // and the rest stayed black.
      body: SizedBox.expand(child: NexusBackdrop(child: _NexusSplash())),
    );
  }
}

/// Creative splash: the logo in a glass tile with a turning colour ring,
/// work icons orbiting around it, "NEXUS" rising letter by letter and a
/// soft loading pill.
class _NexusSplash extends StatelessWidget {
  const _NexusSplash();

  static const List<IconData> _orbitIcons = [
    Icons.event_note_rounded,
    Icons.chat_bubble_rounded,
    Icons.lightbulb_rounded,
    Icons.groups_rounded,
    Icons.assignment_turned_in_rounded,
    Icons.campaign_rounded,
  ];

  // Brand tones only (round 7): burgundy shades with one gold accent.
  static const List<Color> _orbitColors = [
    Color(0xFF7A1426),
    Color(0xFFA5465A),
    Color(0xFF5E0E1C),
    Color(0xFFC8962E),
    Color(0xFF8E2A3C),
    Color(0xFF7A1426),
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
                  active: kNexusDecorativeMotion,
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
                                        .withValues(alpha: .22),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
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
                            active: kNexusDecorativeMotion,
                            duration: const Duration(seconds: 6),
                            builder: (context, t, _) => Transform.rotate(
                              angle: t * 2 * math.pi,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(NexusRadius.full),
                                  gradient: const SweepGradient(
                                    colors: [
                                      Color(0xFF7A1426),
                                      Color(0xFFC8962E),
                                      Color(0xFFA5465A),
                                      Color(0xFF7A1426),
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
                            borderRadius: BorderRadius.circular(NexusRadius.full),
                          ),
                          child: GlassSurface(
                            radius: 34,
                            padding: const EdgeInsets.all(12),
                            sheen: true,
                            sheenForce: true,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(NexusRadius.lg),
                              child: ColoredBox(
                                color: Colors.white,
                                child: Image.asset(
                                  'assets/images/logo.png',
                                  // Its size before it has loaded too, so
                                  // the white tile never pops into place.
                                  width: 82,
                                  height: 82,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => Icon(
                                    Icons.hub_rounded,
                                    size: 48,
                                    color: p.primary,
                                  ),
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
          // NEXUS rising letter by letter (a Latin name: always left to
          // right, or Arabic shows it as "SUXEN")
          Row(
            textDirection: TextDirection.ltr,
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
                      color: p.isDark ? p.softInk : p.primary,
                      style: AppTypography.asSerif(TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2,
                        height: 1,
                      )),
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
              context.l10n.learnShareGrowTogether,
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
              padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 18, 10),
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
                    context.l10n.gettingThingsReady,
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
