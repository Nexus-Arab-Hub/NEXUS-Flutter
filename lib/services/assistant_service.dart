import 'assistant_attachment.dart';

typedef AssistantReply = ({String? sessionId, String reply});

abstract class AssistantService {
  /// Only an authenticated gateway can resolve mentioned conversations.
  bool get supportsChatMentions => false;

  Future<AssistantReply> send({
    required String prompt,
    required Iterable<String> conversationIds,
    String? sessionId,
    List<AssistantAttachment> attachments = const [],
    void Function(String)? onPartial,
    void Function(String)? onStatus,
  });

  void dispose();
}
