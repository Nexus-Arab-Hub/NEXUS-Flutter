import 'dart:ui' as ui;
import 'dart:async';

import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/auth_service.dart';
import '../services/auth_session.dart';
import '../services/chat_service.dart';
import '../services/notification_service.dart';
import '../services/push_notification_service.dart';
import '../navigation/workspace_requests.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'workspace_screen.dart';
import 'chat_screen.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  int _currentIndex = 0;
  int? _tapTarget;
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
    _KeepAlive(
      child: HomeScreen(
        shownSignal: _homeShown,
        useParentBackdrop: true,
        onOpenWorkspaces: () => unawaited(_onTabTapped(1)),
        onAddWorkspace: (request) async {
          await _onTabTapped(1);
          workspaceAddRequests.value = request;
        },
      ),
    ),
    const _KeepAlive(child: WorkspaceScreen(useParentBackdrop: true)),
    const _KeepAlive(child: ChatScreen(useParentBackdrop: true)),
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
    unawaited(_startPushNotifications());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = NotificationService.pendingLaunchConversationId;
      if (pending != null) {
        NotificationService.pendingLaunchConversationId = null;
        NotificationService.navigateToConversation(pending);
      }
    });
  }

  /// Signed-in session started (login or app start): ask for the
  /// notification permission in context, then register this device for
  /// pushes so notifications arrive with the app closed or the phone locked.
  Future<void> _startPushNotifications() async {
    // Registration does not need the permission, so it starts first.
    final registration = PushNotificationService.instance.onSignedIn();
    // One POST_NOTIFICATIONS prompt (Android 13+) covers both local and
    // FCM notifications.
    try {
      await NotificationService.instance.requestPermissions();
    } catch (_) {}
    await registration;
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
      SnackBar(
        content: Text(context.l10n.yourSessionHasExpiredPleaseLog),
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

  /// System Back on Workspaces or Chats returns to Home instead of closing
  /// the app (it used to exit from any tab); Back on Home exits as before.
  bool get _canExitOnBack => _currentIndex == 0 && _tapTarget == null;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _canExitOnBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_onTabTapped(0));
      },
      child: _buildShell(context),
    );
  }

  Widget _buildShell(BuildContext context) {
    return NexusBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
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
            // Keep scroll and view state while pausing hidden-tab animations.
            children: [
              for (var i = 0; i < _screens.length; i++)
                TickerMode(enabled: i == _currentIndex, child: _screens[i]),
            ],
          ),
        ),
        // Docked, full-width bar (N4): edge-to-edge targets (Fitts) in
        // the position every phone app uses (Jakob), with a hairline above.
        bottomNavigationBar: ChatTabBar(
          controller: _pageController,
          selectedIndex: _tapTarget ?? _currentIndex,
          onTap: _onTabTapped,
        ),
      ),
    );
  }
}

/// Fixed tab destinations with an indicator that follows the page viewport.
///
/// With [controller], only the indicator listens to the page position: it
/// moves by a paint-only translation in its own repaint boundary, so a
/// swipe frame rebuilds and re-lays out nothing else in the bar (the tabs
/// rebuild only when [selectedIndex] changes). Without it, [page] places
/// the indicator.
class ChatTabBar extends StatelessWidget {
  final double page;
  final PageController? controller;
  final int selectedIndex;
  final ValueChanged<int> onTap;

  const ChatTabBar({
    super.key,
    this.page = 0,
    this.controller,
    required this.selectedIndex,
    required this.onTap,
  });

  static const _items = [
    (icon: Icons.home_outlined, active: Icons.home_rounded),
    (icon: Icons.layers_outlined, active: Icons.layers_rounded),
    (icon: Icons.chat_bubble_outline_rounded, active: Icons.chat_bubble_rounded),
  ];

  static String _labelOf(BuildContext context, int index) => switch (index) {
        0 => context.l10n.tabHome,
        1 => context.l10n.tabWorkspaces,
        _ => context.l10n.tabChats,
      };

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final maxPage = (_items.length - 1).toDouble();
    // Built once per bar build; only the translation below follows swipes.
    // The indicator is a glass pill behind the selected destination (as
    // the iOS tab bar); it slides with the page while swiping.
    final indicatorBox = FractionallySizedBox(
      widthFactor: 1 / _items.length,
      heightFactor: 1,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: LiquidGlass(
          key: const ValueKey('shell-tab-indicator'),
          tint: (p.isDark ? p.accent : p.primary).withValues(alpha: .07),
          child: const SizedBox.expand(),
        ),
      ),
    );
    Widget placed(double value) => FractionalTranslation(
          // One unit = one tab width; mirrored for right-to-left.
          translation: Offset(
            (rtl ? -1 : 1) * value.clamp(0.0, maxPage),
            0,
          ),
          child: indicatorBox,
        );
    final pageController = controller;
    // A floating glass bar, as on the iPhone. Its blur is the only live
    // blur in the shell: one small capsule, so scrolling stays smooth.
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 8),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: LiquidGlass(
                  radius: 32,
                  translucent: true,
                  child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: pageController == null
                        ? placed(page)
                        : AnimatedBuilder(
                            animation: pageController,
                            builder: (context, _) => placed(
                              pageController.hasClients
                                  ? (pageController.page ??
                                      selectedIndex.toDouble())
                                  : selectedIndex.toDouble(),
                            ),
                          ),
                  ),
                ),
              ),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < _items.length; i++)
                      Expanded(child: _tab(p, i)),
                  ],
                ),
              ),
            ],
          ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tab(NexusPalette p, int index) {
    final item = _items[index];
    final selected = selectedIndex == index;
    final foreground = selected ? p.accent : p.ink2;
    return ValueListenableBuilder<bool>(
      valueListenable: index == 2
          ? ChatUnreadIndicator.hasUnreadChats
          : const AlwaysStoppedAnimation(false),
      builder: (context, unread, _) => Semantics(
        button: true,
        selected: selected,
        label: _labelOf(context, index),
        value: unread ? context.l10n.unreadMessagesHint : null,
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(21),
          ),
          overlayColor: WidgetStateProperty.fromMap({
            WidgetState.pressed: p.accent.withValues(alpha: .16),
            WidgetState.focused: p.accent.withValues(alpha: .14),
            WidgetState.hovered: p.accent.withValues(alpha: .08),
            WidgetState.any: Colors.transparent,
          }),
          onTap: () => onTap(index),
          child: ExcludeSemantics(
            child: Stack(
              alignment: Alignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 60),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 7,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // The unread dot is pinned to the icon's own top
                        // corner, so it stays on the icon at any tab width.
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Icon(
                              selected ? item.active : item.icon,
                              size: 22,
                              color: foreground,
                            ),
                            if (unread)
                              PositionedDirectional(
                                top: -2,
                                end: -3,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: p.accent,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: p.ground,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: const SizedBox.square(dimension: 9),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        // One line at any text size: a long label shrinks
                        // to its tab instead of breaking mid-word.
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _labelOf(context, index),
                            maxLines: 1,
                            style: NexusText.cap(p).copyWith(
                              color: foreground,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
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
