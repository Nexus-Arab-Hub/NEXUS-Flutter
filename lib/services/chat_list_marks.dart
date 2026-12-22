import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Conversation ids the user pinned to the top of the chat list or marked
/// as unread. Kept on this phone only, separately for every account.
typedef ChatMarks = ({Set<String> pinned, Set<String> unread});

class ChatListMarks {
  ChatListMarks._();

  static const _prefsKey = 'nexus_chat_marks_';
  static const ChatMarks _none = (pinned: {}, unread: {});

  static final marks = ValueNotifier<ChatMarks>(_none);

  static String _account = '';
  static Future<void>? _loading;

  static bool isPinned(String conversationId) =>
      marks.value.pinned.contains(conversationId);
  static bool isMarkedUnread(String conversationId) =>
      marks.value.unread.contains(conversationId);

  static Future<void> ensureLoaded(String account) {
    if (account.isEmpty) return Future.value();
    if (account == _account) return _loading ?? Future.value();
    _account = account;
    return _loading = _load(account);
  }

  static Future<void> _load(String account) async {
    var saved = _none;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsKey$account');
      if (raw != null) {
        final json = jsonDecode(raw) as Map;
        saved = (
          pinned: {...(json['pinned'] as List).cast<String>()},
          unread: {...(json['unread'] as List).cast<String>()},
        );
      }
    } catch (e) {
      debugPrint('CHAT: pinned chats could not be read: ${e.runtimeType}');
    }
    if (account == _account) marks.value = saved;
  }

  static Future<void> setPinned(String conversationId, bool on) =>
      _change(conversationId, pinned: on);

  static Future<void> setUnread(String conversationId, bool on) =>
      _change(conversationId, unread: on);

  static Future<void> _change(String id, {bool? pinned, bool? unread}) async {
    final account = _account;
    if (account.isEmpty || id.isEmpty) return;
    await _loading;
    if (account != _account) return;
    Set<String> changed(Set<String> ids, bool? on) => on == null
        ? ids
        : on
        ? {...ids, id}
        : ({...ids}..remove(id));
    final next = (
      pinned: changed(marks.value.pinned, pinned),
      unread: changed(marks.value.unread, unread),
    );
    if (next.pinned.length == marks.value.pinned.length &&
        next.unread.length == marks.value.unread.length) {
      return;
    }
    marks.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_prefsKey$account',
        jsonEncode({
          'pinned': next.pinned.toList(),
          'unread': next.unread.toList(),
        }),
      );
    } catch (e) {
      debugPrint('CHAT: pinned chats could not be saved: ${e.runtimeType}');
    }
  }

  /// Forgets what is in memory; what is saved stays. Called on sign-out.
  static void clearMemory() {
    _account = '';
    _loading = null;
    marks.value = _none;
  }
}
