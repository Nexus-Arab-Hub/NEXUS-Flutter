import '../models/chat_models.dart';

/// What a chat showed when it was last left, so opening it again shows its
/// newest messages in the first frame. SQLite stays the source of truth:
/// the chat reads it right after, and a chat not found here opens from it.
typedef RecentMessages = ({
  List<ChatMessage> messages,
  int? floorSeqId,
  bool hasOlder,
  Set<int> hiddenSeqIds,
});

class ChatRecentMessages {
  static const _maxChats = 20;
  static final _chats = <(String, String), RecentMessages>{};

  /// Changes on sign-out: a chat opened before it may not be kept after.
  static int get session => _session;
  static int _session = 0;

  static RecentMessages? get(String account, String conversationId) {
    final key = (account, conversationId);
    final found = _chats.remove(key);
    if (found != null) _chats[key] = found; // the most recently used
    return found;
  }

  /// Keeps the newest [limit] of [shown] (oldest first), and the unsent.
  static void put(
    String account,
    String conversationId,
    RecentMessages shown, {
    required int limit,
    required int session,
  }) {
    if (account.isEmpty || session != _session) return;
    final key = (account, conversationId);
    _chats.remove(key);
    if (shown.messages.isEmpty) return;

    final sent = [
      for (final m in shown.messages)
        if (m.seqId != null) m.seqId!,
    ]..sort();
    final trimmed = sent.length > limit;
    final floor = trimmed ? sent[sent.length - limit] : shown.floorSeqId;
    _chats[key] = (
      messages: List.unmodifiable([
        for (final m in shown.messages)
          if (!trimmed || m.seqId == null || m.seqId! >= floor!) m,
      ]),
      floorSeqId: floor,
      hasOlder: trimmed || shown.hasOlder,
      hiddenSeqIds: Set.unmodifiable(shown.hiddenSeqIds),
    );
    while (_chats.length > _maxChats) {
      _chats.remove(_chats.keys.first);
    }
  }

  /// A message of [conversationId] was deleted, hidden or edited: its old
  /// content must not show again, not even for a moment.
  static void forget(String conversationId) =>
      _chats.removeWhere((key, _) => key.$2 == conversationId);

  static void clear() {
    _session++;
    _chats.clear();
  }
}
