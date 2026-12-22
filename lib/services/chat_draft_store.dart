import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the user was writing in each conversation, kept on this phone when
/// they leave it. Separate for every account.
class ChatDraftStore {
  ChatDraftStore._();

  static const _prefsKey = 'nexus_chat_drafts_';

  /// Conversation id → text, for the signed-in account. The chat list
  /// listens to it to show "Draft:".
  static final drafts = ValueNotifier<Map<String, String>>(const {});

  static String _account = '';
  static Future<void>? _loading;

  static Future<void> ensureLoaded(String account) {
    if (account.isEmpty) return Future.value();
    if (account == _account) return _loading ?? Future.value();
    _account = account;
    return _loading = _load(account);
  }

  static Future<void> _load(String account) async {
    var saved = const <String, String>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsKey$account');
      if (raw != null) {
        saved = Map<String, String>.from(jsonDecode(raw) as Map);
      }
    } catch (e) {
      debugPrint('CHAT: drafts could not be read: ${e.runtimeType}');
    }
    if (account == _account) drafts.value = saved;
  }

  static String of(String conversationId) =>
      drafts.value[conversationId] ?? '';

  /// Keeps [text] for [conversationId]; blank text removes its draft.
  static Future<void> save(
    String account,
    String conversationId,
    String text,
  ) async {
    if (account.isEmpty || conversationId.isEmpty) return;
    // Also moves the update out of the caller's build or dispose.
    await ensureLoaded(account);
    if (account != _account) return;
    final draft = text.trim().isEmpty ? '' : text;
    if (of(conversationId) == draft) return;
    final next = {...drafts.value}..remove(conversationId);
    if (draft.isNotEmpty) next[conversationId] = draft;
    drafts.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (next.isEmpty) {
        await prefs.remove('$_prefsKey$account');
      } else {
        await prefs.setString('$_prefsKey$account', jsonEncode(next));
      }
    } catch (e) {
      debugPrint('CHAT: draft could not be saved: ${e.runtimeType}');
    }
  }

  /// Forgets what is in memory; what is saved stays. Called on sign-out,
  /// so the next account never sees these drafts.
  static void clearMemory() {
    _account = '';
    _loading = null;
    drafts.value = const {};
  }
}
