import 'dart:async';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:flutter/foundation.dart';

import 'auth_session.dart';

/// Lets the push handler's background isolate refresh an expired access
/// token without racing the app.
///
/// Refresh tokens are single-use: the backend revokes one as soon as it is
/// used. If the app (main isolate) and the background isolate both refreshed
/// at once, the second would present a revoked token and sign the user out.
/// So:
/// - while the app's main isolate is running, the background isolate asks
///   it to refresh, and the app's own single in-flight refresh is reused;
/// - when the app is not running, no one else can be using the refresh
///   token, so the background isolate refreshes itself.
class AuthRefreshBridge {
  AuthRefreshBridge._();

  static const String portName = 'nexus.auth.refresh';

  static ReceivePort? _port;

  /// Main isolate, once at startup: answers refresh requests from
  /// background isolates with this isolate's [session].
  static void serve(AuthSession session) {
    if (_port != null) return;
    final port = ReceivePort();
    IsolateNameServer.removePortNameMapping(portName);
    IsolateNameServer.registerPortWithName(port.sendPort, portName);
    _port = port;
    port.listen((Object? message) async {
      if (message is! SendPort) return;
      RefreshResult result;
      try {
        result = await session.refresh();
      } catch (_) {
        result = RefreshResult.temporaryFailure;
      }
      message.send(result.name);
    });
  }

  /// Stops answering (tests, or a signed-out shell).
  static void stopServing() {
    final port = _port;
    if (port == null) return;
    IsolateNameServer.removePortNameMapping(portName);
    port.close();
    _port = null;
  }

  /// Background isolate: refreshes through the running app when there is
  /// one, else with [localSession] (default [AuthSession.instance]).
  /// No answer from the app within [timeout] counts as a temporary failure:
  /// refreshing here too could race it.
  static Future<RefreshResult> refreshFromBackground({
    AuthSession? localSession,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final app = IsolateNameServer.lookupPortByName(portName);
    if (app == null) {
      debugPrint('AUTH_BRIDGE: app not running; refreshing here');
      return (localSession ?? AuthSession.instance).refresh();
    }

    final reply = ReceivePort();
    try {
      app.send(reply.sendPort);
      final answer = await reply.first.timeout(timeout);
      return RefreshResult.values.firstWhere(
        (r) => r.name == answer,
        orElse: () => RefreshResult.temporaryFailure,
      );
    } on TimeoutException {
      debugPrint('AUTH_BRIDGE: the app did not answer; not refreshing here');
      return RefreshResult.temporaryFailure;
    } finally {
      reply.close();
    }
  }
}
