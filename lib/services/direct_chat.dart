import '../models/chat_models.dart';
import 'chat_service.dart';

/// The one-to-one chat with [peerId], never a duplicate:
///
/// 1. this phone's cached conversations,
/// 2. else the server's list (a chat started on another device),
/// 3. else a new direct chat is created ([create]) and loaded ([load]);
///    when it can't be loaded yet, [fallback] stands in for it.
///
/// Returns the conversation and whether it was created now. A failing
/// server list (offline) is skipped; a failing [create] throws.
Future<({ChatConversation conversation, bool created})>
    resolveDirectConversation({
  required String peerId,
  required Future<List<ChatConversation>> Function() cached,
  required Future<List<ChatConversation>> Function() remote,
  required Future<String> Function() create,
  required Future<ChatConversation> Function(String id) load,
  required ChatConversation Function(String id) fallback,
}) async {
  final local = ChatService.findDirectConversationWith(await cached(), peerId);
  if (local != null) return (conversation: local, created: false);

  try {
    final fromServer =
        ChatService.findDirectConversationWith(await remote(), peerId);
    if (fromServer != null) return (conversation: fromServer, created: false);
  } catch (_) {
    // Offline or the list failed: fall through to creating the chat.
  }

  final id = await create();
  try {
    return (conversation: await load(id), created: true);
  } catch (_) {
    return (conversation: fallback(id), created: true);
  }
}
