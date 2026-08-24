import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/token_storage.dart';
import 'login_screen.dart';
import 'main_layout.dart';

/// Decides where to send the user on app launch:
/// - No tokens at all → LoginScreen
/// - Valid (non-expired) access token → MainLayout directly
/// - Expired access token but a refresh token exists → try to
///   silently refresh; success → MainLayout, failure → LoginScreen
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final TokenStorage _tokenStorage = TokenStorage();
  final AuthService _authService = AuthService();

  @override
  void initState() {
    super.initState();
    _resolveSession();
  }

  @override
  void dispose() {
    _authService.dispose();
    super.dispose();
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

    try {
      await _authService.refreshToken();

      if (!mounted) return;

      _goToApp();
    } on AuthServiceException catch (_) {
      // Refresh token missing/invalid/expired -> user must log in
      // again. Tokens were already cleared inside refreshToken().
      _goToLogin();
    } catch (_) {
      _goToLogin();
    }
  }

  void _goToApp() {
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (context) => const MainLayout()),
    );
  }

  void _goToLogin() {
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (context) => const LoginScreen()),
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