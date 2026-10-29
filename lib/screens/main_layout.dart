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
import '../widgets/nexus_ui/nexus_ui.dart';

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
      unawaited(_requestNotificationPermission());
    });
  }

  /// Android 13+ silently drops every notification until the user grants
  /// POST_NOTIFICATIONS, and nothing else asks for it. The system shows the
  /// prompt only while the permission is undecided, so this is a no-op once
  /// the user has answered (or on Android 12 and older).
  Future<void> _requestNotificationPermission() async {
    try {
      final granted = await NotificationService.instance.requestPermissions();
      debugPrint('NOTIFICATION_SERVICE: permission granted=$granted');
    } catch (e) {
      debugPrint('NOTIFICATION_SERVICE: permission request failed: $e');
    }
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
    return NexusThemeScope(
      builder: (context, palette) => Scaffold(
        backgroundColor: palette.ground,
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
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
            child: _GlassNavBar(
              currentIndex: _currentIndex,
              onTap: _onTabTapped,
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating liquid-glass pill bar (design `.nav`): 70 px glass pill, the
/// active tab is a maroon capsule with icon + label, the others are round
/// icon buttons. A soft shine crosses the bar every few seconds.
class _GlassNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const _GlassNavBar({required this.currentIndex, required this.onTap});

  static const _items = [
    (label: 'Home', icon: Icons.home_outlined, active: Icons.home_rounded),
    (
      label: 'Workspaces',
      icon: Icons.layers_outlined,
      active: Icons.layers_rounded
    ),
    (
      label: 'Chats',
      icon: Icons.chat_bubble_outline_rounded,
      active: Icons.chat_bubble_rounded
    ),
  ];

  static const Duration _move = Duration(milliseconds: 420);
  static const Curve _curve = Cubic(.3, 1.3, .5, 1); // gentle spring

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 350),
        child: GlassSurface(
          radius: 999,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          blurSigma: 22,
          sheen: true,
          sheenForce: true,
          sheenDelay: const Duration(milliseconds: 1500),
          child: SizedBox(
            height: 70,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                for (var i = 0; i < _items.length; i++) _tab(context, p, i),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tab(BuildContext context, NexusPalette p, int i) {
    final item = _items[i];
    final selected = i == currentIndex;
    final fg = selected ? Colors.white : p.ink3;

    Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: Icon(
            selected ? item.active : item.icon,
            key: ValueKey(selected),
            size: 22,
            color: fg,
          ),
        ),
        AnimatedSize(
          duration: _move,
          curve: _curve,
          child: selected
              ? Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    item.label,
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: PressScale(
        pressedScale: .94,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(i),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedContainer(
                duration: _move,
                curve: Curves.easeOutCubic,
                height: 50,
                constraints: const BoxConstraints(minWidth: 50),
                padding: EdgeInsets.symmetric(horizontal: selected ? 18 : 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: selected
                      ? LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: p.isDark
                              ? const [
                                  Color(0xFFCF4561),
                                  Color(0xFFB8304A),
                                  Color(0xFF962239),
                                ]
                              : const [
                                  Color(0xF2A3283D),
                                  Color(0xF27A1426),
                                  Color(0xF25C0F1D),
                                ],
                          stops: const [0, .6, 1],
                        )
                      : null,
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: (p.isDark
                                    ? const Color(0xFFB8304A)
                                    : const Color(0xFF7A1426))
                                .withValues(alpha: .3),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ]
                      : const [],
                ),
                child: content,
              ),
              if (selected)
                // light caught on the capsule's top edge
                Positioned(
                  left: 16,
                  right: 16,
                  top: 0,
                  height: 1.5,
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.white.withValues(alpha: .42),
                    ),
                  ),
                ),
              if (i == 2)
                Positioned(
                  top: 11,
                  right: selected ? 10 : 13,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: ChatUnreadIndicator.hasUnreadChats,
                    builder: (context, hasUnread, _) => hasUnread
                        ? Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE0466A),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: p.isDark
                                    ? const Color(0xFF1E121A)
                                    : Colors.white,
                                width: 2,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
            ],
          ),
        ),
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