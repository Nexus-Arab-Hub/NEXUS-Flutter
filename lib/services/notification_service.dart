import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../navigation/chat_route.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local_storage/daos/conversation_members_dao.dart';
import '../local_storage/daos/users_dao.dart';
import '../models/chat_models.dart';
import '../screens/chat_detail_screen.dart';
import 'chat_service.dart';
import 'push_notification_service.dart';
import '../core/theme/app_typography.dart';
import '../l10n/l10n.dart';
import '../utils/local_uuid.dart';
import 'chat_draft_store.dart';

/// Top-level navigator key used for notification-tap routing.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// Tracks which conversation is actively visible on screen and whether the
/// application is currently in the foreground.
class ActiveConversationTracker with WidgetsBindingObserver {
  ActiveConversationTracker._();
  static final ActiveConversationTracker instance =
      ActiveConversationTracker._();

  final List<String> _navigationStack = [];
  bool _isAppInForeground = true;

  bool get isAppInForeground => _isAppInForeground;

  @visibleForTesting
  set isAppInForegroundForTesting(bool value) => _isAppInForeground = value;

  void init() {
    WidgetsBinding.instance.addObserver(this);
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppInForeground = (state == AppLifecycleState.resumed);
  }

  /// Pushes a conversation ID onto the active navigation stack.
  void pushConversation(String conversationId) {
    if (conversationId.trim().isEmpty) return;
    _navigationStack.add(conversationId);
  }

  /// Pops a conversation ID from the active navigation stack.
  void popConversation(String conversationId) {
    _navigationStack.remove(conversationId);
  }

  /// Whether the user is actively viewing [conversationId] on screen.
  ///
  /// Always returns false if the app is backgrounded/minimized so that incoming
  /// messages can trigger system notifications even if ChatDetailScreen remains
  /// mounted in the background.
  bool isActivelyViewing(String conversationId) {
    if (!_isAppInForeground) return false;
    return _navigationStack.isNotEmpty &&
        _navigationStack.last == conversationId;
  }

  /// Clears all navigation stack state (e.g. on logout).
  void clear() {
    _navigationStack.clear();
    _isAppInForeground = true;
  }
}

/// In-memory coalescing and throttling state for a single conversation.
class _ConversationCoalesceBuffer {
  final String conversationId;
  int unreadCount = 0;
  final List<String> recentSnippets = [];
  DateTime? lastAlertTime;
  Timer? activeThrottleTimer;
  bool hasPendingUpdate = false;
  String? conversationTitle;
  bool isTitleAuthoritative = false;

  _ConversationCoalesceBuffer({required this.conversationId});

  void addSnippet(String snippet) {
    recentSnippets.add(snippet);
    if (recentSnippets.length > 5) {
      recentSnippets.removeAt(0);
    }
  }

  void dispose() {
    activeThrottleTimer?.cancel();
    activeThrottleTimer = null;
  }
}

/// 100% client-side local notification service.
///
/// Handles notification display, deduplication, deterministic per-conversation
/// IDs, anti-spam burst coalescing, and tap-to-open navigation.
class NotificationService {
  NotificationService._({
    FlutterLocalNotificationsPlugin? plugin,
    ConversationMembersDao? membersDao,
    ChatService? chatService,
    UsersDao? usersDao,
  })  : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _membersDao = membersDao ?? const ConversationMembersDao(),
        _chatService = chatService ?? ChatService.shared,
        _usersDao = usersDao ?? const UsersDao();

  @visibleForTesting
  NotificationService.custom({
    FlutterLocalNotificationsPlugin? plugin,
    ConversationMembersDao? membersDao,
    ChatService? chatService,
    UsersDao? usersDao,
  })  : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _membersDao = membersDao ?? const ConversationMembersDao(),
        _chatService = chatService ?? ChatService.shared,
        _usersDao = usersDao ?? const UsersDao();

  static NotificationService? _instance;
  static NotificationService get instance => _instance ??= NotificationService._();

  @visibleForTesting
  static void setInstanceForTesting(NotificationService service) {
    _instance = service;
  }

  final FlutterLocalNotificationsPlugin _plugin;
  final ConversationMembersDao _membersDao;
  final ChatService _chatService;
  final UsersDao _usersDao;

  /// Bounded in-memory sender display name cache for fast burst lookups.
  final Map<String, String> _senderNameCache = {};
  final List<String> _senderNameCacheOrder = [];
  static const int _maxSenderNameCacheSize = 200;

  void _cacheSenderName(String userId, String name) {
    if (userId.isEmpty || name.isEmpty) return;
    if (_senderNameCache.containsKey(userId)) {
      _senderNameCache[userId] = name;
      return;
    }
    _senderNameCache[userId] = name;
    _senderNameCacheOrder.add(userId);
    if (_senderNameCacheOrder.length > _maxSenderNameCacheSize) {
      final oldest = _senderNameCacheOrder.removeAt(0);
      _senderNameCache.remove(oldest);
    }
  }

  /// Resolves the sender's display name from message metadata, in-memory cache,
  /// local SQLite users table, or remote batch lookup, avoiding generic usernames.
  Future<String> _resolveSenderDisplayName(ChatMessage message) async {
    final senderId = message.senderId.trim();

    // 1. In-memory cache hit (0ms during message bursts)
    if (senderId.isNotEmpty && _senderNameCache.containsKey(senderId)) {
      return _senderNameCache[senderId]!;
    }

    // 2. Direct message senderName if non-generic display name
    final directName = message.senderName.trim();
    if (directName.isNotEmpty &&
        directName.toLowerCase() != 'user' &&
        !directName.startsWith('@')) {
      if (senderId.isNotEmpty) {
        _cacheSenderName(senderId, directName);
      }
      return directName;
    }

    // 3. Local SQLite query via UsersDao
    if (senderId.isNotEmpty) {
      try {
        final userRow = await _usersDao.getUserById(senderId);
        if (userRow != null) {
          final display = (userRow.displayName ?? '').trim();
          if (display.isNotEmpty && display.toLowerCase() != 'user') {
            _cacheSenderName(senderId, display);
            return display;
          }
          final username = (userRow.username ?? '').trim();
          if (username.isNotEmpty && username.toLowerCase() != 'user') {
            final cleanUser = username.startsWith('@')
                ? username.substring(1).trim()
                : username;
            if (cleanUser.isNotEmpty && cleanUser.toLowerCase() != 'user') {
              _cacheSenderName(senderId, cleanUser);
              return cleanUser;
            }
          }
        }
      } catch (_) {}

      // 4. Remote lookup if available with bounded fast timeout
      try {
        final nameMap = await _chatService
            .getUserNamesBatch([senderId])
            .timeout(const Duration(milliseconds: 1500));
        final resolved = (nameMap[senderId] ?? '').trim();
        if (resolved.isNotEmpty && resolved.toLowerCase() != 'user') {
          final clean = resolved.startsWith('@')
              ? resolved.substring(1).trim()
              : resolved;
          if (clean.isNotEmpty && clean.toLowerCase() != 'user') {
            _cacheSenderName(senderId, clean);
            return clean;
          }
        }
      } catch (_) {}
    }

    // 5. Fallback to directName cleaned of '@'
    if (directName.isNotEmpty && directName.toLowerCase() != 'user') {
      final clean = directName.startsWith('@')
          ? directName.substring(1).trim()
          : directName;
      if (clean.isNotEmpty && clean.toLowerCase() != 'user') {
        if (senderId.isNotEmpty) _cacheSenderName(senderId, clean);
        return clean;
      }
    }

    return 'User';
  }

  /// Asynchronously completes sender name resolution in the background if the initial
  /// attempt produced a provisional fallback, silently upgrading the notification card
  /// in-place without triggering extra sound or vibration.
  void _resolveAndUpgradeTitleInBackground(
    String conversationId,
    String senderId,
    String? conversationTitle,
  ) {
    unawaited(() async {
      try {
        final nameMap = await _chatService
            .getUserNamesBatch([senderId])
            .timeout(const Duration(seconds: 5));
        final resolved = (nameMap[senderId] ?? '').trim();
        if (resolved.isEmpty || resolved.toLowerCase() == 'user') return;

        final clean = resolved.startsWith('@')
            ? resolved.substring(1).trim()
            : resolved;
        if (clean.isEmpty || clean.toLowerCase() == 'user') return;

        _cacheSenderName(senderId, clean);

        final buffer = _buffers[conversationId];
        if (buffer != null && !buffer.isTitleAuthoritative) {
          if (conversationTitle != null && conversationTitle.isNotEmpty) {
            buffer.conversationTitle = conversationTitle;
          } else {
            buffer.conversationTitle = clean;
          }
          buffer.isTitleAuthoritative = true;

          // Silent in-place notification update using the EXACT same notification ID
          await _postNotification(buffer, alert: false);
        }
      } catch (_) {}
    }());
  }

  static const String channelId = 'nexus_chat_notifications';
  static const String channelName = 'Chat Messages';
  static const String channelDescription = 'Incoming chat notifications';
  static const String notificationGroupKey = 'com.nexus.app.CHAT_GROUP';

  /// Conversation ID queued when the app was launched by tapping a notification
  /// from a terminated state.
  static String? pendingLaunchConversationId;

  /// In-memory buffer per conversation for coalescing bursts.
  final Map<String, _ConversationCoalesceBuffer> _buffers = {};

  /// Circular FIFO deduplication set to avoid unbound memory growth.
  final Set<String> _recentNotifiedKeys = {};
  final List<String> _recentNotifiedKeysOrder = [];
  static const int _maxDedupKeys = 500;

  /// Cooldown window during which subsequent messages update silently.
  static const Duration alertCooldown = Duration(seconds: 10);

  /// Coalescing throttle duration during rapid message bursts.
  static const Duration throttleDuration = Duration(milliseconds: 1000);

  bool _isInitialized = false;

  /// Initializes the local notification plugin, creates notification channels,
  /// and checks for app launch from notification.
  Future<void> init() async {
    if (_isInitialized) return;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationResponse,
    );

    // Create Android high-priority channel
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
      const channel = AndroidNotificationChannel(
        channelId,
        channelName,
        description: channelDescription,
        importance: Importance.high,
        enableVibration: true,
        playSound: true,
      );
      await androidPlugin.createNotificationChannel(channel);
    }

    // Capture launch details if opened from terminated state
    final launchDetails = await _plugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp ?? false) {
      final payload = launchDetails?.notificationResponse?.payload;
      if (payload != null && payload.isNotEmpty) {
        pendingLaunchConversationId = payload;
        // Typed while the app was closed. The system can hand over the same
        // launch twice, so this is kept as a draft, never sent unseen.
        final typed = _replyIn(launchDetails!.notificationResponse!);
        if (typed != null) await _keepAsDraft(payload, typed);
      }
    }

    _isInitialized = true;
  }

  /// Requests notification permission on Android 13+ (API 33+) and iOS.
  Future<bool> requestPermissions() async {
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      final granted = await androidPlugin.requestNotificationsPermission();
      return granted ?? false;
    }

    final iosPlugin = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (iosPlugin != null) {
      final granted = await iosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }

    return true;
  }

  /// Entry point called from ChatService._handleIncomingFrame when a
  /// Atomically checks if [key] has been claimed. If not claimed, reserves it
  /// immediately in the same synchronous turn and returns true. Returns false if already claimed.
  bool reserveNotificationKey(String key) {
    if (_recentNotifiedKeys.contains(key)) {
      return false;
    }
    _addDedupKey(key);
    return true;
  }

  /// Entry point called from ChatService._handleIncomingFrame when a
  /// live PUSH_MESSAGE arrives.
  Future<void> handleIncomingPushMessage(
    ChatMessage message, {
    String? conversationTitle,
  }) async {
    // 1. Must never notify for own messages or deleted messages
    if (message.isMe || message.isDeleted || message.kind == ChatMessageKind.deleted) {
      return;
    }

    final convId = message.conversationId.trim();
    if (convId.isEmpty) return;

    // 2. Read watermark check: if message sequence is already marked read in SQLite
    String currentUserId = '';
    try {
      currentUserId = await _chatService.getCurrentUserId() ?? '';
    } catch (_) {}

    if (currentUserId.isNotEmpty && message.seqId != null) {
      try {
        final member = await _membersDao.getMember(convId, currentUserId);
        if (member != null && message.seqId! <= member.lastReadSeqId) {
          return;
        }
      } catch (_) {}
    }

    // 3. Race-safe atomic check and reserve
    final dedupKey = '$convId:${message.seqId ?? message.localId}';
    if (!reserveNotificationKey(dedupKey)) {
      return;
    }

    // 4. Active conversation check: suppress if actively viewing in foreground
    if (ActiveConversationTracker.instance.isActivelyViewing(convId)) {
      return;
    }

    // 4b. In the background, FCM already shows this message; don't add a
    // second, socket-driven notification for it.
    if (_pushCoversBackground()) {
      return;
    }

    // 5. Retrieve or create conversation coalesce buffer
    final buffer = _buffers.putIfAbsent(
      convId,
      () => _ConversationCoalesceBuffer(conversationId: convId),
    );

    buffer.unreadCount++;

    // Format bounded snippet
    final sender = await _resolveSenderDisplayName(message);
    final snippet = conversationTitle != null && conversationTitle.isNotEmpty
        ? '$sender: ${message.previewText}'
        : message.previewText;

    buffer.addSnippet(snippet);

    final wasProvisional = !buffer.isTitleAuthoritative;
    final isGeneric = buffer.conversationTitle == null ||
        buffer.conversationTitle!.trim().isEmpty ||
        !buffer.isTitleAuthoritative ||
        buffer.conversationTitle!.trim().toLowerCase() == 'user';

    if (conversationTitle != null && conversationTitle.isNotEmpty) {
      buffer.conversationTitle = conversationTitle;
      buffer.isTitleAuthoritative = true;
    } else if (isGeneric && sender.isNotEmpty && sender.toLowerCase() != 'user') {
      buffer.conversationTitle = sender;
      buffer.isTitleAuthoritative = true;
    } else if (buffer.conversationTitle == null || buffer.conversationTitle!.isEmpty) {
      buffer.conversationTitle = sender;
      buffer.isTitleAuthoritative = (sender.isNotEmpty && sender.toLowerCase() != 'user');
    }

    if (!buffer.isTitleAuthoritative && message.senderId.trim().isNotEmpty) {
      _resolveAndUpgradeTitleInBackground(convId, message.senderId.trim(), conversationTitle);
    }

    // 6. Alert Policy: check if alert cooldown has elapsed
    final now = DateTime.now();
    final shouldAlert = buffer.lastAlertTime == null ||
        now.difference(buffer.lastAlertTime!) > alertCooldown;

    // 7. Throttling / Coalescing:
    if (buffer.activeThrottleTimer == null) {
      // First message or throttle expired: alert immediately (0ms latency)!
      await _postNotification(buffer, alert: shouldAlert);
      if (shouldAlert) {
        buffer.lastAlertTime = now;
      }
      buffer.activeThrottleTimer = Timer(
        throttleDuration,
        () => _onThrottleTick(convId),
      );
    } else {
      // Burst in progress: do NOT spawn new timer or call OS IPC
      buffer.hasPendingUpdate = true;
      if (wasProvisional && buffer.isTitleAuthoritative) {
        // One-time silent update to immediately upgrade provisional "User" to authoritative name
        await _postNotification(buffer, alert: false);
      }
    }
  }

  /// Handles a batch of genuinely missed messages recovered during sync.
  Future<void> handleRecoveredSyncMessages(
    String conversationId,
    List<ChatMessage> messages, {
    String? conversationTitle,
  }) async {
    final convId = conversationId.trim();
    if (convId.isEmpty || messages.isEmpty) return;

    String currentUserId = '';
    try {
      currentUserId = await _chatService.getCurrentUserId() ?? '';
    } catch (_) {}

    int lastReadSeqId = 0;
    if (currentUserId.isNotEmpty) {
      try {
        final member = await _membersDao.getMember(convId, currentUserId);
        lastReadSeqId = member?.lastReadSeqId ?? 0;
      } catch (_) {}
    }

    final qualifying = <ChatMessage>[];

    for (final message in messages) {
      // 1. Must never notify for own messages or deleted messages
      if (message.isMe || message.isDeleted || message.kind == ChatMessageKind.deleted) {
        continue;
      }
      // 2. Read watermark check: ignore if already read
      if (message.seqId != null && message.seqId! <= lastReadSeqId) {
        continue;
      }
      // 3. Race-safe atomic check and reserve
      final dedupKey = '$convId:${message.seqId ?? message.localId}';
      if (!reserveNotificationKey(dedupKey)) {
        continue;
      }
      qualifying.add(message);
    }

    if (qualifying.isEmpty) return;

    // 4. Active conversation check: suppress if actively viewing in foreground
    if (ActiveConversationTracker.instance.isActivelyViewing(convId)) {
      return;
    }

    // 4b. In the background, FCM already announced these messages.
    if (_pushCoversBackground()) {
      return;
    }

    // 5. Retrieve or create conversation coalesce buffer
    final buffer = _buffers.putIfAbsent(
      convId,
      () => _ConversationCoalesceBuffer(conversationId: convId),
    );

    buffer.unreadCount += qualifying.length;

    final missingSenderIds = qualifying
        .map((m) => m.senderId.trim())
        .where((id) => id.isNotEmpty && !_senderNameCache.containsKey(id))
        .toSet()
        .toList();

    if (missingSenderIds.isNotEmpty) {
      try {
        final nameMap = await _chatService
            .getUserNamesBatch(missingSenderIds)
            .timeout(const Duration(milliseconds: 2500));
        for (final entry in nameMap.entries) {
          final name = entry.value.trim();
          if (name.isNotEmpty && name.toLowerCase() != 'user') {
            final clean = name.startsWith('@') ? name.substring(1).trim() : name;
            if (clean.isNotEmpty && clean.toLowerCase() != 'user') {
              _cacheSenderName(entry.key, clean);
            }
          }
        }
      } catch (_) {}
    }

    for (final message in qualifying) {
      final sender = await _resolveSenderDisplayName(message);
      final snippet = conversationTitle != null && conversationTitle.isNotEmpty
          ? '$sender: ${message.previewText}'
          : message.previewText;
      buffer.addSnippet(snippet);

      final isGeneric = buffer.conversationTitle == null ||
          buffer.conversationTitle!.trim().isEmpty ||
          !buffer.isTitleAuthoritative ||
          buffer.conversationTitle!.trim().toLowerCase() == 'user';

      if (conversationTitle != null && conversationTitle.isNotEmpty) {
        buffer.conversationTitle = conversationTitle;
        buffer.isTitleAuthoritative = true;
      } else if (isGeneric && sender.isNotEmpty && sender.toLowerCase() != 'user') {
        buffer.conversationTitle = sender;
        buffer.isTitleAuthoritative = true;
      } else if (buffer.conversationTitle == null || buffer.conversationTitle!.isEmpty) {
        buffer.conversationTitle = sender;
        buffer.isTitleAuthoritative = (sender.isNotEmpty && sender.toLowerCase() != 'user');
      }
    }

    if (!buffer.isTitleAuthoritative && qualifying.isNotEmpty) {
      final lastSenderId = qualifying.last.senderId.trim();
      if (lastSenderId.isNotEmpty) {
        _resolveAndUpgradeTitleInBackground(convId, lastSenderId, conversationTitle);
      }
    }

    // 6. Alert Policy: check if alert cooldown has elapsed
    final now = DateTime.now();
    final shouldAlert = buffer.lastAlertTime == null ||
        now.difference(buffer.lastAlertTime!) > alertCooldown;

    // 7. Throttling / Coalescing:
    if (buffer.activeThrottleTimer == null) {
      await _postNotification(buffer, alert: shouldAlert);
      if (shouldAlert) {
        buffer.lastAlertTime = now;
      }
      buffer.activeThrottleTimer = Timer(
        throttleDuration,
        () => _onThrottleTick(convId),
      );
    } else {
      buffer.hasPendingUpdate = true;
    }
  }

  /// True when the app is in the background and this install is registered
  /// for FCM pushes: the system shows the push, so a local notification
  /// for the same message would be a duplicate.
  bool _pushCoversBackground() =>
      !ActiveConversationTracker.instance.isAppInForeground &&
      PushNotificationService.instance.hasActiveRegistration;

  void _onThrottleTick(String conversationId) async {
    final buffer = _buffers[conversationId];
    if (buffer == null) return;

    if (buffer.hasPendingUpdate) {
      buffer.hasPendingUpdate = false;
      // Post silent in-place update
      await _postNotification(buffer, alert: false);
      // Restart throttle timer for ongoing bursts
      buffer.activeThrottleTimer = Timer(
        throttleDuration,
        () => _onThrottleTick(conversationId),
      );
    } else {
      buffer.activeThrottleTimer = null;
    }
  }

  Future<void> _postNotification(
    _ConversationCoalesceBuffer buffer, {
    required bool alert,
  }) async {
    try {
      String currentUserId = '';
      try {
        currentUserId = await _chatService.getCurrentUserId() ?? '';
      } catch (_) {}

      final notificationId = await getPersistentNotificationId(
        buffer.conversationId,
        currentUserId,
      );

      final title = buffer.conversationTitle ?? 'New message';
      final body = buffer.unreadCount <= 1
          ? buffer.recentSnippets.last
          : '${buffer.unreadCount} new messages';

      // ---- Nexus look: chat-style notification with colourful avatars ----
      final parsed = <(String, String)>[
        for (final snippet in buffer.recentSnippets)
          _splitSnippet(snippet, title),
      ];
      final isGroup = parsed.any((m) => m.$1 != title);
      final now = DateTime.now();
      final messages = <Message>[];
      for (var i = 0; i < parsed.length; i++) {
        final sender = parsed[i].$1;
        final senderIcon = await _avatarPng(sender);
        messages.add(
          Message(
            parsed[i].$2,
            now.subtract(Duration(seconds: parsed.length - 1 - i)),
            Person(
              name: sender,
              key: sender,
              icon:
                  senderIcon == null ? null : ByteArrayAndroidIcon(senderIcon),
            ),
          ),
        );
      }
      final chatAvatar = await _avatarPng(title);

      final styledAndroid = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        styleInformation: MessagingStyleInformation(
          const Person(name: 'You', key: 'me'),
          conversationTitle: isGroup ? title : null,
          groupConversation: isGroup,
          messages: messages,
        ),
        largeIcon:
            chatAvatar == null ? null : ByteArrayAndroidBitmap(chatAvatar),
        icon: 'ic_notification',
        color: const Color(0xFF7A1426),
        category: AndroidNotificationCategory.message,
        subText: buffer.unreadCount > 1
            ? 'Nexus · ${buffer.unreadCount} new'
            : 'Nexus',
        ticker: '$title: $body',
        onlyAlertOnce: !alert,
        groupKey: notificationGroupKey,
        visibility: NotificationVisibility.private,
        autoCancel: true,
        actions: _actions(),
      );

      final darwinDetails = DarwinNotificationDetails(
        presentAlert: alert,
        presentSound: alert,
        presentBadge: true,
        subtitle: buffer.unreadCount > 1
            ? '${buffer.unreadCount} new messages'
            : null,
        threadIdentifier: buffer.conversationId,
      );

      try {
        await _plugin.show(
          notificationId,
          title,
          body,
          NotificationDetails(android: styledAndroid, iOS: darwinDetails),
          payload: buffer.conversationId,
        );
      } catch (e) {
        // Fallback to the previous plain style (e.g. icon resource missing).
        debugPrint('NOTIFICATION_SERVICE: styled show failed, fallback: $e');
        final inboxStyle = InboxStyleInformation(
          buffer.recentSnippets,
          contentTitle: title,
          summaryText: '${buffer.unreadCount} new messages',
        );
        final androidDetails = AndroidNotificationDetails(
          channelId,
          channelName,
          channelDescription: channelDescription,
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: inboxStyle,
          color: const Color(0xFF7A1426),
          onlyAlertOnce: !alert,
          groupKey: notificationGroupKey,
          visibility: NotificationVisibility.private,
          autoCancel: true,
          actions: _actions(),
        );
        await _plugin.show(
          notificationId,
          title,
          body,
          NotificationDetails(android: androidDetails, iOS: darwinDetails),
          payload: buffer.conversationId,
        );
      }
    } catch (e) {
      debugPrint('NOTIFICATION_SERVICE: show error: $e');
    }
  }

  /// "Laila: hello" → (Laila, hello). Snippets without a sender prefix
  /// belong to [fallbackSender] (direct chats).
  static (String, String) _splitSnippet(String snippet, String fallbackSender) {
    final i = snippet.indexOf(': ');
    if (i > 0 && i <= 40) {
      return (snippet.substring(0, i).trim(), snippet.substring(i + 2));
    }
    return (fallbackSender, snippet);
  }

  static final Map<String, Uint8List> _avatarCache = {};

  static const List<List<Color>> _avatarGradients = [
    [Color(0xFFFF7EA0), Color(0xFF8A1E3A)],
    [Color(0xFF8FB4FF), Color(0xFF2B4C9B)],
    [Color(0xFFFFB36B), Color(0xFFC2410C)],
    [Color(0xFF6FD3A4), Color(0xFF1B5E40)],
    [Color(0xFFB79BFF), Color(0xFF4A2A8F)],
    [Color(0xFF6FE0DA), Color(0xFF0E6764)],
    [Color(0xFFD05A74), Color(0xFF5C0F1D)],
  ];

  /// Round gradient avatar with initials, drawn in-app (PNG bytes).
  static Future<Uint8List?> _avatarPng(String name) async {
    final key = name.trim().isEmpty ? '?' : name.trim();
    final cached = _avatarCache[key];
    if (cached != null) return cached;
    try {
      const size = 128.0;
      var h = 7;
      for (final c in key.codeUnits) {
        h = (h * 31 + c) & 0x7fffffff;
      }
      final colors = _avatarGradients[h % _avatarGradients.length];
      final words =
          key.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      final initials = words.isEmpty
          ? '?'
          : (words.length == 1
                  ? words.first.characters.take(2).toString()
                  : '${words[0].characters.first}${words[1].characters.first}')
              .toUpperCase();

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      const center = Offset(size / 2, size / 2);
      canvas.drawCircle(
        center,
        size / 2,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            const Offset(size, size),
            colors,
          ),
      );
      // playful doodles
      canvas.drawCircle(
        const Offset(size * .78, size * .22),
        size * .1,
        Paint()..color = Colors.white.withValues(alpha: .22),
      );
      canvas.drawCircle(
        center,
        size / 2 - 7,
        Paint()
          ..color = Colors.white.withValues(alpha: .3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: initials,
          style: const TextStyle(
            fontFamily: AppTypography.sansFamily,
            fontSize: 46,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset((size - tp.width) / 2, (size - tp.height) / 2),
      );
      final image =
          await recorder.endRecording().toImage(size.toInt(), size.toInt());
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = data?.buffer.asUint8List();
      if (bytes != null) _avatarCache[key] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Cancels the notification for [conversationId] and clears its coalesce state.
  Future<void> cancelNotification(String conversationId) async {
    try {
      String currentUserId = '';
      try {
        currentUserId = await _chatService.getCurrentUserId() ?? '';
      } catch (_) {}

      final notificationId = await getPersistentNotificationId(
        conversationId,
        currentUserId,
      );
      await _plugin.cancel(notificationId);
    } catch (_) {}

    final buffer = _buffers.remove(conversationId);
    buffer?.dispose();
  }

  /// Fully clears all notifications, timers, buffers, and active scopes on logout.
  Future<void> reset() async {
    try {
      await _plugin.cancelAll();
    } catch (_) {}

    for (final buffer in _buffers.values) {
      buffer.dispose();
    }
    _buffers.clear();
    _recentNotifiedKeys.clear();
    _recentNotifiedKeysOrder.clear();
    _senderNameCache.clear();
    _senderNameCacheOrder.clear();
    ActiveConversationTracker.instance.clear();
    pendingLaunchConversationId = null;
  }

  void _addDedupKey(String key) {
    if (_recentNotifiedKeys.contains(key)) return;
    _recentNotifiedKeys.add(key);
    _recentNotifiedKeysOrder.add(key);
    if (_recentNotifiedKeysOrder.length > _maxDedupKeys) {
      final oldest = _recentNotifiedKeysOrder.removeAt(0);
      _recentNotifiedKeys.remove(oldest);
    }
  }

  /// Generates a strictly unique, collision-safe, account-isolated 32-bit positive
  /// integer ID that persists across app restarts.
  static Future<int> getPersistentNotificationId(
    String conversationId,
    String userId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final userKey = userId.trim().isEmpty ? 'local' : userId.trim();
    final prefKey = 'notif_id_${userKey}_${conversationId.trim()}';

    final existing = prefs.getInt(prefKey);
    if (existing != null) {
      return existing;
    }

    const counterKey = 'notif_counter_global';
    final current = prefs.getInt(counterKey) ?? 1000;
    final nextId = current + 1;

    await prefs.setInt(counterKey, nextId);
    await prefs.setInt(prefKey, nextId);

    return nextId;
  }

  static const String replyActionId = 'reply';

  /// The answer box on a notification this app shows. (While the app is in
  /// the background, Android draws the server's push itself, without it.)
  static List<AndroidNotificationAction> _actions() => [
    AndroidNotificationAction(
      replyActionId,
      currentL10n().reply,
      showsUserInterface: true,
      allowGeneratedReplies: true,
      inputs: [AndroidNotificationActionInput(label: currentL10n().message)],
    ),
  ];

  static String? _replyIn(NotificationResponse response) {
    if (response.actionId != replyActionId) return null;
    final text = response.input?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  Future<void> _keepAsDraft(String conversationId, String text) async {
    try {
      final account = await _chatService.getCurrentUserId() ?? '';
      await ChatDraftStore.ensureLoaded(account);
      final before = ChatDraftStore.of(conversationId);
      if (before.endsWith(text)) return;
      await ChatDraftStore.save(
        account,
        conversationId,
        before.isEmpty ? text : '$before\n$text',
      );
    } catch (e) {
      debugPrint('NOTIFICATION_SERVICE: reply not kept: ${e.runtimeType}');
    }
  }

  /// Sends what was typed in a notification. Without a connection the
  /// message waits in the outbox like any other.
  Future<void> replyTo(String conversationId, String text) async {
    unawaited(cancelNotification(conversationId));
    if (ChatService.isTextTooLong(text)) {
      await _keepAsDraft(conversationId, text);
      await navigateToConversation(conversationId);
      return;
    }
    try {
      await _chatService.markAllRead(conversationId);
    } catch (e) {
      debugPrint('NOTIFICATION_SERVICE: not marked read: ${e.runtimeType}');
    }
    try {
      await _chatService.sendTextMessage(
        localId: newLocalUuid(),
        conversationId: conversationId,
        text: text,
      );
    } catch (e) {
      debugPrint('NOTIFICATION_SERVICE: reply waits to be sent: '
          '${e.runtimeType}');
    }
  }

  static void _onNotificationResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload != null && payload.trim().isNotEmpty) {
      final typed = _replyIn(response);
      if (typed != null) {
        unawaited(instance.replyTo(payload.trim(), typed));
        return;
      }
      navigateToConversation(payload.trim());
    }
  }

  /// Navigates to the conversation screen using the app's standard navigation.
  static Future<void> navigateToConversation(String conversationId) async {
    if (conversationId.trim().isEmpty) return;

    if (ActiveConversationTracker.instance.isActivelyViewing(conversationId)) {
      return;
    }

    try {
      final chat = await ChatService.shared.getConversation(conversationId);
      final nav = appNavigatorKey.currentState;
      if (nav != null) {
        nav.push(
          ChatRoute(
            builder: (context) => ChatDetailScreen(chat: chat),
          ),
        );
      }
    } catch (e) {
      debugPrint('NOTIFICATION_SERVICE: navigation failed for $conversationId: $e');
    }
  }
}
