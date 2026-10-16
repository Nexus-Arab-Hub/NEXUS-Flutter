import 'dart:async';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/auth_service.dart';
import '../services/auth_session.dart';
import '../services/chat_service.dart';
import '../services/notification_service.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'workspace_screen.dart';
import 'chat_screen.dart';

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  int _currentIndex = 0;
  late final PageController _pageController;

  /// The application-scoped service/socket: the bottom-nav dot used to
  /// open its OWN second WebSocket through a dedicated ChatService
  /// instance, doubling every frame and every ack. ChatService.shared is
  /// the single connection now; opening/closing screens reuse it.
  final ChatService _chatIndicatorService = ChatService.shared;
  StreamSubscription<Map<String, dynamic>>? _chatIndicatorSubscription;
  VoidCallback? _unreadDotListener;
  StreamSubscription<void>? _sessionExpiredSubscription;
  bool _handlingSessionExpiry = false;

  /// Bumped whenever the Home tab is shown again, so the keep-alive Home
  /// can refresh stale data (it is never re-created).
  final ValueNotifier<int> _homeShown = ValueNotifier<int>(0);

  late final List<Widget> _screens = [
    _KeepAlive(child: HomeScreen(shownSignal: _homeShown)),
    const _KeepAlive(child: WorkspaceScreen()),
    const _KeepAlive(child: ChatScreen()),
  ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _currentIndex);
    _sessionExpiredSubscription =
        AuthSession.instance.onSessionExpired.listen((_) {
      unawaited(_onSessionExpired());
    });
    unawaited(_bootstrapChatUnreadIndicator());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = NotificationService.pendingLaunchConversationId;
      if (pending != null) {
        NotificationService.pendingLaunchConversationId = null;
        NotificationService.navigateToConversation(pending);
      }
    });
  }

  @override
  void dispose() {
    final listener = _unreadDotListener;
    if (listener != null) {
      _chatIndicatorService.unreadIndicatorListenable
          .removeListener(listener);
    }
    _chatIndicatorSubscription?.cancel();
    _sessionExpiredSubscription?.cancel();
    // Never dispose() the shared service: other screens still use it. The
    // socket belongs to the app session, not to this widget (logout calls
    // ChatService.disconnectShared()).
    _pageController.dispose();
    _homeShown.dispose();
    super.dispose();
  }

  /// The refresh token was rejected (tokens already cleared): tear the
  /// session down like a logout and return to the login screen instead of
  /// leaving every screen failing with "token not found".
  Future<void> _onSessionExpired() async {
    if (_handlingSessionExpiry || !mounted) return;
    _handlingSessionExpiry = true;

    final authService = AuthService();
    try {
      await authService.logout();
    } catch (e) {
      debugPrint('SESSION EXPIRED TEARDOWN ERROR: $e');
    } finally {
      authService.dispose();
    }

    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('Your session has expired. Please log in again.'),
      ),
    );
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const LoginScreen()),
      (route) => false,
    );
  }

  Future<void> _bootstrapChatUnreadIndicator() async {
    await _refreshChatUnreadIndicator();

    // Mirror the service-maintained unread state (driven by PUSH_MESSAGE /
    // MESSAGE_DELETED / MESSAGE_READ frames + the per-conversation syncs of
    // whichever screen is open) onto the legacy static indicator all
    // badges read. The REST repaint in _onTabTapped remains as a broader
    // reconciliation for conversation-level changes.
    void syncDot() {
      ChatUnreadIndicator.setHasUnread(
        _chatIndicatorService.unreadIndicatorListenable.value,
      );
    }

    _unreadDotListener = syncDot;
    _chatIndicatorService.unreadIndicatorListenable.addListener(syncDot);
    syncDot();

    // Shared-socket miss-risk window: this layout does not own frames.
    // Keep the subscription purely as a wake-up for the REST repaint —
    // every frame type means 'something changed, the dot may be stale'.
    await _connectChatUnreadIndicator();
  }

  Future<void> _refreshChatUnreadIndicator() async {
    try {
      final data = await _chatIndicatorService.fetchChats();
      ChatUnreadIndicator.setHasUnread(
        data.conversations.any((conversation) => conversation.hasUnread),
      );
    } catch (e) {
      debugPrint('CHAT_DIAG: bottom-nav unread refresh failed: $e');
    }
  }

  Future<void> _connectChatUnreadIndicator() async {
    try {
      // Listen BEFORE connecting: frames are delivered through the
      // service's long-lived stream, so the subscription survives every
      // reconnect — previously a failed first connect left the shell
      // without a listener for the rest of the session.
      await _chatIndicatorSubscription?.cancel();

      _chatIndicatorSubscription =
          _chatIndicatorService.frames.listen((frame) {
        // PUSH_MESSAGE is fully covered by the service-driven notifier —
        // no repaint needed. MESSAGE_READ / MESSAGE_DELETED can clear the
        // dot: recompute it from SQLite (offline-proof, no REST storm per
        // frame). Only conversation-level changes justify a full REST
        // repaint of the list.
        switch (_chatIndicatorService.frameType(frame)) {
          case 'CONVERSATION_UPDATED':
          case 'CONVERSATION_DELETED':
            unawaited(_refreshChatUnreadIndicator());
            break;
          case 'MESSAGE_READ':
          case 'MESSAGE_DELETED':
            unawaited(_chatIndicatorService.refreshUnreadIndicator());
            break;
        }
      });

      // The shell owns the session's connection: connect now, and let the
      // connection manager reconnect on network return / app resume /
      // drops. Never throws; failures are retried with backoff.
      await _chatIndicatorService.startConnectionManagement();
    } catch (e) {
      debugPrint('CHAT_DIAG: bottom-nav unread socket failed: $e');
    }
  }

  void _onTabTapped(int index) {
    setState(() => _currentIndex = index);

    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );

    if (index == 2) {
      unawaited(_refreshChatUnreadIndicator());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageView(
        controller: _pageController,
        physics: const NeverScrollableScrollPhysics(),
        onPageChanged: (index) {
          setState(() => _currentIndex = index);

          // Home is kept alive: tell it it is visible again (it re-fetches
          // only when its data is stale).
          if (index == 0) _homeShown.value++;

          if (index == 2) {
            unawaited(_refreshChatUnreadIndicator());
          }
        },
        children: _screens,
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: const Color(0xFFE5E7EB),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.07),
                blurRadius: 18,
                spreadRadius: 1,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(27),
            child: BottomNavigationBar(
              currentIndex: _currentIndex,
              onTap: _onTabTapped,
              type: BottomNavigationBarType.fixed,
              elevation: 0,
              backgroundColor: const Color(0x00D6EAF8),
              selectedItemColor: const Color(0xFF7D0418),
              unselectedItemColor: const Color(0xFF676B6A),
              selectedFontSize: 12.5,
              unselectedFontSize: 12.5,
              selectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w700,
              ),
              unselectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w500,
              ),
              items: [
                const BottomNavigationBarItem(
                  icon: Icon(Icons.home_filled),
                  label: 'Home',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Icons.workspaces),
                  label: 'Workspaces',
                ),
                BottomNavigationBarItem(
                  icon: ValueListenableBuilder<bool>(
                    valueListenable: ChatUnreadIndicator.hasUnreadChats,
                    builder: (context, hasUnread, _) {
                      return _NavigationIconWithUnreadDot(
                        icon: Icons.chat_bubble_outline_rounded,
                        showDot: hasUnread,
                      );
                    },
                  ),
                  label: 'Chats',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavigationIconWithUnreadDot extends StatelessWidget {
  final IconData icon;
  final bool showDot;

  const _NavigationIconWithUnreadDot({
    required this.icon,
    required this.showDot,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 28,
      height: 24,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Icon(icon),
          if (showDot)
            Positioned(
              top: 0,
              right: 2,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: const Color(0xFFE53935),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white,
                    width: 1.3,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Keeps each tab's state alive when switched away, mimicking IndexedStack's
/// state-preservation behavior inside a PageView.
class _KeepAlive extends StatefulWidget {
  final Widget child;

  const _KeepAlive({required this.child});

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}