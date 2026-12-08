import 'dart:async';

import 'package:flutter/foundation.dart';

/// Who is typing in which conversation, from the backend's TYPING frames.
///
/// TYPING is an ephemeral pulse: senders repeat `is_typing: true` about
/// every 2 s and send `false` when they stop. A pulse that is not renewed
/// within [ttl] expires on its own, so a sender that disconnects mid-typing
/// never leaves "typing…" on screen.
class ChatTypingTracker {
  ChatTypingTracker({this.ttl = const Duration(milliseconds: 3500)});

  /// The backend recommends a 3–3.5 s receiver display TTL.
  final Duration ttl;

  final ValueNotifier<Map<String, List<String>>> _typing =
      ValueNotifier(const {});
  final Map<String, Map<String, Timer>> _timers = {};

  /// conversation id → ids of the members typing there, in the order they
  /// started. Conversations with nobody typing are absent.
  ValueListenable<Map<String, List<String>>> get typing => _typing;

  List<String> typingIn(String conversationId) =>
      _typing.value[conversationId] ?? const [];

  /// Applies one TYPING frame from [userId].
  void onTyping(String conversationId, String userId, bool isTyping) {
    if (conversationId.isEmpty || userId.isEmpty) return;
    if (!isTyping) {
      clearUser(conversationId, userId);
      return;
    }
    final timers = _timers.putIfAbsent(conversationId, () => {});
    timers.remove(userId)?.cancel();
    timers[userId] = Timer(ttl, () => clearUser(conversationId, userId));
    final current = typingIn(conversationId);
    if (!current.contains(userId)) {
      _publish(conversationId, [...current, userId]);
    }
  }

  /// [userId] stopped typing in [conversationId] (or their message arrived).
  void clearUser(String conversationId, String userId) {
    final timers = _timers[conversationId];
    timers?.remove(userId)?.cancel();
    if (timers != null && timers.isEmpty) _timers.remove(conversationId);
    final current = typingIn(conversationId);
    if (current.contains(userId)) {
      _publish(conversationId, [
        for (final id in current)
          if (id != userId) id,
      ]);
    }
  }

  /// Connection lost: nobody's pulses can arrive any more.
  void clearAll() {
    for (final timers in _timers.values) {
      for (final timer in timers.values) {
        timer.cancel();
      }
    }
    _timers.clear();
    if (_typing.value.isNotEmpty) _typing.value = const {};
  }

  void _publish(String conversationId, List<String> userIds) {
    final next = Map<String, List<String>>.of(_typing.value);
    if (userIds.isEmpty) {
      next.remove(conversationId);
    } else {
      next[conversationId] = List.unmodifiable(userIds);
    }
    _typing.value = Map.unmodifiable(next);
  }

  void dispose() {
    clearAll();
    _typing.dispose();
  }
}

/// Sends this user's TYPING pulses for the conversation being written in.
///
/// [notify] on every edit sends `is_typing: true` at most once per [pulse]
/// and keeps it alive while the user types; after [idle] without edits (or
/// on [stop], e.g. when the message is sent) one `is_typing: false` follows.
class ChatTypingSender {
  ChatTypingSender({
    required this.send,
    this.pulse = const Duration(seconds: 2),
    this.idle = const Duration(seconds: 3),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Writes one TYPING frame; returns false when it could not be sent.
  final bool Function(String conversationId, bool isTyping) send;
  final Duration pulse;
  final Duration idle;
  final DateTime Function() _clock;

  final Map<String, DateTime> _lastSentAt = {};
  final Map<String, Timer> _idleTimers = {};

  void notify(String conversationId) {
    if (conversationId.isEmpty) return;
    final now = _clock();
    final last = _lastSentAt[conversationId];
    if (last == null || now.difference(last) >= pulse) {
      if (send(conversationId, true)) {
        _lastSentAt[conversationId] = now;
      }
    }
    _idleTimers.remove(conversationId)?.cancel();
    _idleTimers[conversationId] = Timer(idle, () => stop(conversationId));
  }

  void stop(String conversationId) {
    _idleTimers.remove(conversationId)?.cancel();
    // Only a "typing" that was actually announced needs a "stopped".
    if (_lastSentAt.remove(conversationId) == null) return;
    send(conversationId, false);
  }

  /// The socket closed: receivers expire our pulses on their own.
  void reset() {
    for (final timer in _idleTimers.values) {
      timer.cancel();
    }
    _idleTimers.clear();
    _lastSentAt.clear();
  }
}
