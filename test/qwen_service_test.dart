import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/assistant_attachment.dart';
import 'package:nexus/services/qwen_service.dart';

ChatMessage message(
  int seq,
  String text, {
  bool deleted = false,
  String id = 'selected',
}) => ChatMessage(
  localId: 'local-$seq',
  conversationId: id,
  senderId: 'private-id',
  senderName: 'Sara',
  senderAvatar: '',
  isMe: false,
  kind: ChatMessageKind.text,
  status: ChatMessageStatus.sent,
  seqId: seq,
  createdAt: DateTime.utc(2026, 12, 29, 15, seq),
  text: text,
  isDeleted: deleted,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('Qwen sends recent selected text once and resets history', () async {
    final calls = <http.Request>[];
    final service = QwenService(
      load: (id) async {
        if (id == 'dm') {
          return (
            name: 'Sara',
            isGroup: false,
            messages: [message(1, 'Hello', id: 'dm')],
          );
        }
        expect(id, 'selected');
        return (
          name: 'Design',
          isGroup: true,
          messages: [
            message(23, 'deleted', deleted: true),
            for (int i = 1; i <= 22; i++) message(i, 'line-$i'),
          ],
        );
      },
      client: MockClient((request) async {
        calls.add(request);
        return http.Response.bytes(
          utf8.encode(
            'event: delta\ndata: {"text":"تم"}\n\nevent: delta\ndata: {"text":"ام"}\n\nevent: done\ndata: {"sessionId":"secret","reusable":true}\n\n',
          ),
          200,
        );
      }),
    );
    await service.saveToken('test-only');
    addTearDown(service.dispose);
    final updates = <String>[];
    final bytes = Uint8List.fromList([65]);
    final reply = await service.send(
      prompt: 'Summary',
      conversationIds: ['selected', 'dm'],
      onPartial: updates.add,
      attachments: [
        AssistantAttachment('notes.txt', 'text/plain', [bytes]),
        AssistantAttachment('photo.png', 'image/png', [bytes]),
        AssistantAttachment('video.mp4', 'video/mp4', [bytes, bytes, bytes]),
        AssistantAttachment('report.pdf', 'application/pdf', [bytes]),
      ],
    );
    expect(reply.reply, 'تمام');
    expect(updates, ['تم', 'تمام']);
    expect(calls.first.url.toString(), 'https://10.101.11.177:9444/chat');
    expect(reply.sessionId, isNull);
    final body = jsonDecode(calls.single.body);
    final prompt = body['text'] as String;
    expect(body['files'][0], {'type': 'text/plain', 'data': 'QQ=='});
    expect(body['files'], hasLength(6));
    expect(body['files'][2], {'type': 'image/jpeg', 'data': 'QQ=='});
    expect(prompt, isNot(contains('private-id')));
    final chats = jsonDecode(
      prompt.split('\n').first.split('requester): ').last,
    );
    expect(chats.first['type'], 'group');
    expect(chats.last['type'], 'direct');
    expect(
      chats.last['messages'].single['sent_at'],
      '2026-12-29T15:01:00.000Z',
    );
    final chat = chats.first;
    expect(chat['messages'], hasLength(20));
    expect(chat['messages'].first['text'], 'line-3');
    expect(chat['messages'].last['sent_at'], '2026-12-29T15:22:00.000Z');
    await service.send(
      prompt: 'Fresh',
      conversationIds: [],
      sessionId: 'secret',
    );
    expect(jsonDecode(calls.last.body), {'text': 'Fresh', 'format': 'text'});
  });

  test(
    'UTF-8 boundaries, statuses, snapshots, done, session reuse and Cairo midnight',
    () async {
      final calls = <http.BaseRequest>[];
      final bodies = <dynamic>[];
      var now = DateTime.utc(2026, 12, 29, 21, 59);
      final service = QwenService(
        clock: () => now,
        client: MockClient.streaming((req, stream) async {
          calls.add(req);
          bodies.add(jsonDecode(await stream.bytesToString()));
          const sse =
              ': ping\r\n\r\nevent: status\r\ndata: {"state":"generating","text":"ignore"}\r\n\r\nevent: snapshot\ndata: {"text":"skip"}\n\nevent: delta\ndata: {"text":" أهلا "}\n\nevent: delta\ndata: {"text":"🌷"}\n\nevent: done\ndata: {"sessionId":"s1","reusable":true,"text":"skip"}\n\n';
          return http.StreamedResponse(
            Stream.fromIterable(utf8.encode(sse).map((b) => [b])),
            200,
          );
        }),
      );
      addTearDown(service.dispose);
      await service.saveToken('test');
      final status = <String>[];
      final result = await service.send(
        prompt: 'Hi',
        conversationIds: [],
        onStatus: status.add,
      );
      expect(status, ['generating']);
      expect(result.reply, ' أهلا 🌷');
      expect(result.sessionId, 's1');
      expect(calls.first.headers['Accept'], 'text/event-stream');
      expect(calls.first.followRedirects, false);
      await service.send(
        prompt: 'Again',
        conversationIds: [],
        sessionId: result.sessionId,
      );
      expect(bodies.last['sessionId'], 's1');
      now = now.add(const Duration(minutes: 2));
      await service.send(
        prompt: 'Tomorrow',
        conversationIds: [],
        sessionId: result.sessionId,
      );
      expect(bodies.last.containsKey('sessionId'), false);
    },
  );

  test(
    'aborting stops the request and incomplete SSE never succeeds',
    () async {
      final ready = Completer<void>();
      var count = 0;
      final service = QwenService(
        client: MockClient.streaming((req, body) async {
          await body.drain<void>();
          if (count++ == 0) {
            ready.complete();
            await (req as http.AbortableRequest).abortTrigger;
            throw http.RequestAbortedException(req.url);
          }
          final event = count == 2 ? 'delta' : 'error';
          return http.StreamedResponse(
            Stream.value(
              utf8.encode('event: $event\ndata: {"text":"unfinished"}\n\n'),
            ),
            200,
          );
        }),
      );
      addTearDown(service.dispose);
      await service.saveToken('test');
      final task = service.send(prompt: 'Hi', conversationIds: []);
      await ready.future;
      service.cancel();
      await expectLater(task, throwsA(QwenFailure.cancelled));
      for (var i = 0; i < 2; i++) {
        await expectLater(
          service.send(prompt: 'Hi', conversationIds: []),
          throwsA(QwenFailure.interrupted),
        );
      }
    },
  );

  test(
    'missing password and inaccessible chats fail before HTTP, LAN denial is explicit',
    () async {
      var count = 0;
      final service = QwenService(
        load: (_) async => throw StateError('no access'),
        client: MockClient((request) async {
          count++;
          return http.Response('LAN only', 403);
        }),
      );
      addTearDown(service.dispose);
      await expectLater(
        service.send(prompt: 'Hi', conversationIds: []),
        throwsA(QwenFailure.denied),
      );
      await service.saveToken('test-only');
      await expectLater(
        service.send(prompt: 'Hi', conversationIds: ['missing']),
        throwsA(QwenFailure.context),
      );
      expect(count, 0);
      await expectLater(
        service.send(prompt: 'Hi', conversationIds: []),
        throwsA(QwenFailure.denied),
      );
      expect(count, 1);
    },
  );
}
