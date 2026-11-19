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
  int? _tapTarget;
  double _tapFrom = 0;
  int _transitionSerial = 0;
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
    _sessionExpiredSubscription = AuthSession.instance.onSessionExpired.listen((
      _,
    ) {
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
      _chatIndicatorService.unreadIndicatorListenable.removeListener(listener);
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
    // badges read. The REST repaint on entering Chats remains as a broader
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

      _chatIndicatorSubscription = _chatIndicatorService.frames.listen((frame) {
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

  void _activateTab(int index) {
    if (_currentIndex == index) return;
    setState(() => _currentIndex = index);
    if (index == 0) _homeShown.value++;
    if (index == 2) unawaited(_chatIndicatorService.refreshUnreadIndicator());
  }

  Future<void> _onTabTapped(int index) async {
    if (!_pageController.hasClients) return;
    final serial = ++_transitionSerial;
    _tapFrom = _pageController.page ?? _currentIndex.toDouble();
    setState(() => _tapTarget = index);
    if (index == 2 && index == _currentIndex) {
      unawaited(_chatIndicatorService.refreshUnreadIndicator());
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(index);
    } else {
      await _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
    if (!mounted || serial != _transitionSerial) return;
    setState(() => _tapTarget = null);
    _activateTab((_pageController.page ?? index.toDouble()).round());
  }

  @override
  Widget build(BuildContext context) {
    return NexusThemeScope(
      builder: (context, palette) => Scaffold(
        backgroundColor: palette.ground,
        body: NotificationListener<ScrollStartNotification>(
          onNotification: (notification) {
            if (notification.depth == 0 &&
                notification.dragDetails != null &&
                _tapTarget != null) {
              _transitionSerial++;
              setState(() => _tapTarget = null);
              _activateTab((_pageController.page ?? 0).round());
            }
            return false;
          },
          child: PageView(
            controller: _pageController,
            physics: const PageScrollPhysics(),
            onPageChanged: (index) {
              if (_tapTarget == null) _activateTab(index);
            },
            // Tabs stay alive when hidden (state and scroll position kept),
            // but their animations, backdrop and tickers pause: they used to
            // keep running offscreen and requesting frames behind the
            // visible tab. Nothing visible changes.
            children: [
              for (var i = 0; i < _screens.length; i++)
                TickerMode(enabled: i == _currentIndex, child: _screens[i]),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
            child: AnimatedBuilder(
              animation: _pageController,
              builder: (context, _) => ChatTabBar(
                page: _pageController.hasClients
                    ? (_pageController.page ?? 0)
                    : 0,
                selectedIndex: _tapTarget ?? _currentIndex,
                tapTarget: _tapTarget,
                tapFrom: _tapFrom,
                onTap: _onTabTapped,
              ),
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
class ChatTabBar extends StatelessWidget {
  final double page;
  final int selectedIndex;
  final int? tapTarget;
  final double tapFrom;
  final ValueChanged<int> onTap;
  const ChatTabBar({
    super.key,
    required this.page,
    required this.selectedIndex,
    required this.onTap,
    this.tapTarget,
    this.tapFrom = 0,
  });

  static const _items = [
    (label: 'Home', icon: Icons.home_outlined, active: Icons.home_rounded),
    (
      label: 'Workspaces',
      icon: Icons.layers_outlined,
      active: Icons.layers_rounded,
    ),
    (
      label: 'Chats',
      icon: Icons.chat_bubble_outline_rounded,
      active: Icons.chat_bubble_rounded,
    ),
  ];

  double _weight(int index) {
    final target = tapTarget;
    if (target == null) return (1 - (page - index).abs()).clamp(0.0, 1.0);
    final distance = target - tapFrom;
    final t = distance.abs() < .001
        ? 1.0
        : ((page - tapFrom) / distance).clamp(0.0, 1.0);
    final sourceWeight = (1 - (tapFrom - index).abs()).clamp(0.0, 1.0);
    return sourceWeight * (1 - t) + (index == target ? t : 0);
  }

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
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Equal base hit targets plus one shared expansion budget. Text keeps
                // its natural width, including at large text scales, under a clip.
                final expansion = (constraints.maxWidth - 150).clamp(
                  0.0,
                  170.0,
                );
                final base = (constraints.maxWidth - expansion) / 3;
                return Row(
                  children: [
                    for (var i = 0; i < _items.length; i++)
                      _tab(context, p, i, base, expansion),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _tab(
    BuildContext context,
    NexusPalette p,
    int index,
    double base,
    double expansion,
  ) {
    final item = _items[index];
    final weight = _weight(index);
    final width = base + expansion * weight;
    final foreground = Color.lerp(p.ink3, Colors.white, weight)!;
    return Semantics(
      button: true,
      selected: selectedIndex == index,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(index),
        child: SizedBox(
          width: width,
          height: 50,
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: p.primary.withValues(alpha: weight),
                  ),
                ),
              ),
              Positioned.fill(
                child: ClipRect(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 22,
                          child: Stack(
                            children: [
                              Opacity(
                                opacity: 1 - weight,
                                child: Icon(
                                  item.icon,
                                  size: 22,
                                  color: foreground,
                                ),
                              ),
                              Opacity(
                                opacity: weight,
                                child: Icon(
                                  item.active,
                                  size: 22,
                                  color: foreground,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ClipRect(
                            child: OverflowBox(
                              alignment: AlignmentDirectional.centerStart,
                              maxWidth: double.infinity,
                              child: Opacity(
                                opacity: weight,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Text(
                                    item.label,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: foreground,
                                    ),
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
              ),
              if (index == 2)
                Positioned(
                  top: 7,
                  right: 8,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: ChatUnreadIndicator.hasUnreadChats,
                    builder: (_, unread, _) => unread
                        ? Container(
                            width: 9,
                            height: 9,
                            decoration: const BoxDecoration(
                              color: Color(0xFFE0466A),
                              shape: BoxShape.circle,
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
