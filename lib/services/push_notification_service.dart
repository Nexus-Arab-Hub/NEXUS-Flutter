 import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui' show DartPluginRegistrant;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'auth_session.dart';
import 'background_delivery.dart';
import 'chat_service.dart';
import 'notification_service.dart';
import 'token_storage.dart';

/// Background FCM handler. It must be a top-level function.
///
/// Android draws the notification from the push's `notification` block by
/// itself. This handler then delivers the message: a short sync of that
/// conversation, the message stored, and its delivery acknowledged so the
/// sender sees two ticks without the app being opened. If Android gives it
/// no time, or the session needs a refresh, nothing is acknowledged and the
/// app catches up when it is opened.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Plugins (secure storage, SQLite, paths) in this background isolate.
  DartPluginRegistrant.ensureInitialized();
  final outcome = await BackgroundDelivery.handle(message.data);
  debugPrint('PUSH: background delivery: ${outcome.name}');
}

/// FCM push integration (Moltaqa push notification guide, Android only).
///
/// - Startup: initialize Firebase, attach `onRegistered`, then `register()`
///   to get the Firebase Installation ID (FID).
/// - Signed in: `PUT /api/v1/notifications/devices` with the FID, on every
///   login, app start and FID change.
/// - Logout: `DELETE /api/v1/notifications/devices` while the access token is
///   still valid.
/// - A push is a doorbell: on tap the app opens the conversation and fetches
///   the real data from the chat API. The push itself is never stored.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  static const String _devicesPath = '/api/v1/notifications/devices';
  static const String _registeredFidKey = 'push_registered_fid';
  static const String _pendingCleanupKey = 'push_pending_cleanup_fids';
  static const String _appVersion =
      String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');

  final TokenStorage _tokenStorage = TokenStorage();
  late final http.Client _client = AuthenticatedClient();

  bool _available = false;
  bool _signedIn = false;
  String? _latestFid;
  Future<void>? _syncInFlight;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  /// Whether FCM is set up on this device (Android with google-services.json).
  bool get isAvailable => _available;

  /// Whether this install has an FID registered for the signed-in account,
  /// i.e. the backend will push to it while the app is in the background.
  bool get hasActiveRegistration => _available && _registeredFid != null;
  String? _registeredFid;

  /// Called once from main() before runApp. Never throws: if Firebase is not
  /// configured the app keeps working with WebSocket notifications only.
  Future<void> init() async {
    if (_available || kIsWeb || !Platform.isAndroid) return;
    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint('PUSH: Firebase not configured, push disabled: $e');
      return;
    }

    final messaging = FirebaseMessaging.instance;
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    final prefs = await SharedPreferences.getInstance();
    _registeredFid = prefs.getString(_registeredFidKey);

    // The listener must be attached BEFORE register() is called.
    _subscriptions.add(messaging.onRegistered.listen(
      _onFidReceived,
      onError: (Object e) => debugPrint('PUSH: FID registration error: $e'),
    ));
    _subscriptions.add(FirebaseMessaging.onMessage.listen(_onForegroundMessage));
    _subscriptions
        .add(FirebaseMessaging.onMessageOpenedApp.listen(_onMessageOpened));

    // Tap that launched the app from a closed state: MainLayout routes to it
    // once the user is inside the app.
    try {
      final initial = await messaging.getInitialMessage();
      final conversationId = _conversationIdOf(initial);
      if (conversationId != null) {
        NotificationService.pendingLaunchConversationId = conversationId;
      }
    } catch (e) {
      debugPrint('PUSH: getInitialMessage failed: $e');
    }

    _available = true;

    // Getting an FID does not need the notification permission; the
    // permission prompt is shown later, in context, by MainLayout.
    unawaited(messaging.register().catchError((Object e) {
      debugPrint('PUSH: register() failed: $e');
    }));
  }

  /// Call when a signed-in session starts (login or app start with a session).
  Future<void> onSignedIn() async {
    _signedIn = true;
    if (!_available) return;
    final fid = _latestFid;
    if (fid != null) {
      await _sync(fid);
    }
    unawaited(_retryPendingCleanup());
  }

  /// Call BEFORE the access token is cleared on logout or push opt-out.
  Future<void> onSigningOut() async {
    _signedIn = false;
    if (!_available) return;
    final fid = _registeredFid ?? _latestFid;
    if (fid != null) {
      try {
        await _unregister(fid).timeout(const Duration(seconds: 6));
      } catch (e) {
        debugPrint('PUSH: unregister on logout failed: $e');
      }
    }
    await _clearLocalRegistration();
  }

  /// Local-only teardown (e.g. the account was deleted: the backend already
  /// removes every device row of a soft-deleted account).
  Future<void> clearLocalState() async {
    _signedIn = false;
    await _clearLocalRegistration();
  }

  Future<void> _clearLocalRegistration() async {
    _registeredFid = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_registeredFidKey);
      await prefs.remove(_pendingCleanupKey);
    } catch (_) {}
  }

  void _onFidReceived(String fid) {
    _latestFid = fid;
    if (_signedIn) unawaited(_sync(fid));
  }

  /// Registers [fid] for the current account, then removes the previous FID
  /// when it rotated. Concurrent calls are serialized.
  Future<void> _sync(String fid) {
    final previous = _syncInFlight ?? Future<void>.value();
    final next = previous.then((_) => _syncNow(fid));
    _syncInFlight = next;
    return next.whenComplete(() {
      if (identical(_syncInFlight, next)) _syncInFlight = null;
    });
  }

  Future<void> _syncNow(String fid) async {
    if (!_signedIn) return;
    final previousFid = _registeredFid;

    const delays = [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 15),
    ];
    for (var attempt = 0; ; attempt++) {
      final status = await _register(fid);
      if (status == 204 || (status >= 200 && status < 300)) break;
      // 400: the request is wrong, retrying it unchanged will not help.
      // 401: AuthenticatedClient already tried a refresh; the session layer
      // decides what happens next. Either way, registration is retried on
      // the next login / app start.
      if (status == 400 || status == 401 || status == 404) {
        debugPrint('PUSH: device registration rejected ($status)');
        return;
      }
      if (attempt >= delays.length || !_signedIn) {
        debugPrint('PUSH: device registration pending ($status)');
        return;
      }
      await Future<void>.delayed(delays[attempt]);
      if (!_signedIn) return;
    }

    _registeredFid = fid;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_registeredFidKey, fid);
    debugPrint('PUSH: device registered');

    if (previousFid != null && previousFid != fid) {
      try {
        await _unregister(previousFid);
      } catch (_) {
        // Keep the new registration active; retry the cleanup later as the
        // same account.
        final pending = prefs.getStringList(_pendingCleanupKey) ?? [];
        if (!pending.contains(previousFid)) {
          await prefs.setStringList(
            _pendingCleanupKey,
            [...pending, previousFid],
          );
        }
      }
    }
  }

  Future<void> _retryPendingCleanup() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getStringList(_pendingCleanupKey) ?? [];
      if (pending.isEmpty) return;
      final remaining = <String>[];
      for (final fid in pending) {
        if (fid == _registeredFid) continue;
        try {
          await _unregister(fid);
        } catch (_) {
          remaining.add(fid);
        }
      }
      await prefs.setStringList(_pendingCleanupKey, remaining);
    } catch (_) {}
  }

  /// Returns the HTTP status (0 on a network error).
  Future<int> _register(String fid) async {
    try {
      final headers = await _headers();
      if (headers == null) return 401;
      final response = await _client
          .put(
            Uri.parse('${ApiConfig.httpBaseUrl}$_devicesPath'),
            headers: headers,
            body: jsonEncode({
              'firebase_installation_id': fid,
              'platform': 'android',
              'app_version': _appVersion,
              'locale': PlatformDispatcher.instance.locale.languageCode,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        // The gateway's error text (never contains tokens) says which side
        // failed, e.g. a 502 when it cannot reach the notification service.
        final body = response.body.length > 200
            ? response.body.substring(0, 200)
            : response.body;
        debugPrint('PUSH: device registration HTTP ${response.statusCode}: '
            '${body.trim()}');
      }
      return response.statusCode;
    } catch (e) {
      debugPrint('PUSH: device registration request failed: $e');
      return 0;
    }
  }

  /// Throws when the server did not confirm the removal.
  Future<void> _unregister(String fid) async {
    final headers = await _headers();
    if (headers == null) throw StateError('no access token');
    final request = http.Request(
      'DELETE',
      Uri.parse('${ApiConfig.httpBaseUrl}$_devicesPath'),
    )
      ..headers.addAll(headers)
      ..body = jsonEncode({'firebase_installation_id': fid});
    final response = await http.Response.fromStream(
      await _client.send(request).timeout(const Duration(seconds: 10)),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('unregister failed (${response.statusCode})');
    }
  }

  Future<Map<String, String>?> _headers() async {
    final token = await _tokenStorage.getAccessToken();
    if (token == null || token.isEmpty) return null;
    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
  }

  /// Foreground push: Android does not draw it. The WebSocket already
  /// delivers (and notifies for) messages while connected, so the push is
  /// only used to recover when the socket is down — never shown twice.
  void _onForegroundMessage(RemoteMessage message) {
    if (_conversationIdOf(message) == null) return;
    if (!_signedIn) return;
    final chat = ChatService.shared;
    if (!chat.isConnected) {
      // Connecting runs the catch-up sync, which shows a local notification
      // for anything genuinely missed (deduplicated per message).
      unawaited(chat.ensureConnected());
    }
  }

  void _onMessageOpened(RemoteMessage message) {
    final conversationId = _conversationIdOf(message);
    if (conversationId == null) return;
    if (_signedIn) {
      unawaited(NotificationService.navigateToConversation(conversationId));
    } else {
      NotificationService.pendingLaunchConversationId = conversationId;
    }
  }

  static String? _conversationIdOf(RemoteMessage? message) {
    if (message == null) return null;
    final data = message.data;
    if (data['type'] != 'chat.message') return null;
    final id = (data['conversation_id'] ?? '').toString().trim();
    return id.isEmpty ? null : id;
  }
}
