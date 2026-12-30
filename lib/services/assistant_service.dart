import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'assistant_attachment.dart';
import 'auth_session.dart';
import 'token_storage.dart';

typedef AssistantReply = ({String? sessionId, String reply});

/// The gateway owns history and resolves conversation IDs after checking
/// membership. The client never forwards cached messages or participant data.
class AssistantService {
  AssistantService({http.Client? client})
    : _client = client ?? AuthenticatedClient();

  final http.Client _client;

  Future<AssistantReply> send({
    required String prompt,
    required Iterable<String> conversationIds,
    String? sessionId,
    List<AssistantAttachment> attachments = const [],
    void Function(String)? onPartial,
    void Function(String)? onStatus,
  }) async {
    final token = await TokenStorage().getAccessToken();
    if (token == null || token.isEmpty) throw StateError('Missing session');
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.httpBaseUrl}/api/v1/assistant/chat'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json; charset=utf-8',
          },
          body: jsonEncode({
            'prompt': prompt,
            if (attachments.isNotEmpty)
              'files': [for (final a in attachments) ...a.files],
            if (conversationIds.isNotEmpty)
              'utc_offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
            'session_id': ?sessionId,
            'context': {'conversation_ids': conversationIds.toSet().toList()},
          }),
        )
        .timeout(const Duration(seconds: 90));
    if (response.statusCode != 200) {
      throw http.ClientException('Assistant request failed');
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body case {
      'session_id': String id,
      'reply': String text,
    } when id.trim().isNotEmpty && text.trim().isNotEmpty) {
      return (sessionId: id, reply: text);
    }
    throw const FormatException('Invalid assistant response');
  }

  void dispose() => _client.close();
}
