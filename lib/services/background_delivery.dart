import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:jwt_decoder/jwt_decoder.dart';

import '../local_storage/daos/messages_dao.dart';
import 'auth_refresh_bridge.dart';
import 'auth_session.dart';
import 'chat_service.dart';
import 'token_storage.dart';

/// What one push-triggered delivery run did.
enum BackgroundDeliveryOutcome {
  /// Not a chat-message push, or its data was incomplete.
  ignored,

  /// No signed-in session on this device.
  signedOut,

  /// The session could not be renewed (refresh failed or the app did not
  /// answer); the app delivers when it is opened.
  sessionExpired,

  /// The pushed message is stored on this device and its delivery was
  /// acknowledged to the server.
  delivered,

  /// The message could not be fetched and stored in time (no connection,
  /// server error, time limit). Nothing was acknowledged; the app catches
  /// up when it is opened.
  notDelivered,
}

/// Delivers a chat message while the app is closed or in the background,
/// woken by its FCM push (NEXUS Background Delivery Report, option C: a
/// short WebSocket, so no backend change is needed).
///
/// The push itself proves nothing: "delivered" is acknowledged only after
/// the message is stored in this device's database, exactly as the app
/// does in the foreground. A run that cannot finish acknowledges nothing,
/// and the normal sync on the next app open recovers it.
class BackgroundDelivery {
  BackgroundDelivery._();

  /// Android gives a push handler a short window; stay well inside it.
  static const Duration timeLimit = Duration(seconds: 15);

  static Future<BackgroundDeliveryOutcome> handle(
    Map<String, dynamic> data, {
    ChatService Function()? createService,
    TokenStorage? tokenStorage,
    Future<RefreshResult> Function()? refreshSession,
    MessagesDao messagesDao = const MessagesDao(),
    Duration limit = timeLimit,
  }) async {
    final conversationId = (data['conversation_id'] ?? '').toString().trim();
    final seqId = int.tryParse((data['message_seq_id'] ?? '').toString());
    if (data['type'] != 'chat.message' ||
        conversationId.isEmpty ||
        seqId == null ||
        seqId <= 0) {
      return BackgroundDeliveryOutcome.ignored;
    }

    final tokens = tokenStorage ?? TokenStorage();
    final token = await tokens.getAccessToken();
    if (token == null || token.isEmpty) {
      return BackgroundDeliveryOutcome.signedOut;
    }
    // Access tokens last about an hour, so a recipient whose app has been
    // closed longer needs a renewed one. Renewed without racing the app:
    // see AuthRefreshBridge.
    if (_isExpired(token)) {
      final result = await (refreshSession ??
          AuthRefreshBridge.refreshFromBackground)();
      final renewed = await tokens.getAccessToken();
      if (result != RefreshResult.refreshed ||
          renewed == null ||
          renewed.isEmpty ||
          _isExpired(renewed)) {
        debugPrint('BACKGROUND_DELIVERY: session not renewed (${result.name})');
        return BackgroundDeliveryOutcome.sessionExpired;
      }
    }

    final service = createService?.call() ?? ChatService(backgroundTask: true);
    try {
      return await _deliver(service, messagesDao, conversationId, seqId)
          .timeout(limit);
    } on TimeoutException {
      debugPrint('BACKGROUND_DELIVERY: time limit reached for '
          '$conversationId seq $seqId');
      return BackgroundDeliveryOutcome.notDelivered;
    } catch (e) {
      debugPrint('BACKGROUND_DELIVERY: failed for $conversationId: $e');
      return BackgroundDeliveryOutcome.notDelivered;
    } finally {
      // Closing sends any acknowledgement still queued on the socket.
      try {
        await service.dispose();
      } catch (_) {}
    }
  }

  static Future<BackgroundDeliveryOutcome> _deliver(
    ChatService service,
    MessagesDao messagesDao,
    String conversationId,
    int seqId,
  ) async {
    // A chat this device has never seen (the first message of a new
    // conversation): its messages can only be stored once it is.
    await service.ensureConversationStored(conversationId);

    // Same path as the foreground catch-up: fetch everything after this
    // device's position, store it in one transaction, then ACK_DELIVERY and
    // SYNC_ACK for what was stored.
    await service.syncConversation(conversationId);

    // Only a stored message counts. (A duplicate push, or one the app had
    // already stored without its ack reaching the server, is acknowledged
    // here too; the server keeps the highest position, so repeats are
    // harmless.)
    final stored =
        await messagesDao.getMessageBySeqId(conversationId, seqId);
    if (stored == null || !service.isConnected) {
      return BackgroundDeliveryOutcome.notDelivered;
    }
    service.ackDelivery(conversationId: conversationId, seqId: seqId);
    return BackgroundDeliveryOutcome.delivered;
  }

  static bool _isExpired(String token) {
    try {
      return JwtDecoder.isExpired(token);
    } catch (_) {
      return false; // not a decodable JWT: let the handshake decide
    }
  }
}
