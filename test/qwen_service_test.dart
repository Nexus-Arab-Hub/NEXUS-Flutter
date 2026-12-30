import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/services/assistant_attachment.dart';
import 'package:nexus/services/qwen_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('Qwen sends raw Base64 attachments in order to the assistant', () async {
    final calls = <http.Request>[];
    final service = QwenService(
      client: MockClient((request) async {
        calls.add(request);
        return http.Response.bytes(
          utf8.encode(
            'event: delta\ndata: {"text":"تم"}\n\n'
            'event: delta\ndata: {"text":"ام"}\n\n'
            'event: done\ndata: {"sessionId":"thread","reusable":true}\n\n',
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
      conversationIds: [],
      onPartial: updates.add,
      attachments: [
        AssistantAttachment('notes.md', 'text/markdown', [bytes]),
        AssistantAttachment('photo.png', 'image/png', [bytes]),
        AssistantAttachment('video.mp4', 'video/mp4', [
          bytes,
          Uint8List.fromList([66]),
          Uint8List.fromList([67]),
        ]),
        AssistantAttachment('report.pdf', 'application/pdf', [bytes]),
      ],
    );
    expect(reply.reply, 'تمام');
    expect(updates, ['تم', 'تمام']);
    final request = calls.single;
    expect(request.url.toString(), 'https://10.101.11.177:9444/chat');
    expect(request.headers['Authorization'], 'Bearer test-only');
    expect(reply.sessionId, 'thread');
    expect(jsonDecode(request.body), {
      'text':
          'Video frames from video.mp4 at 10%, 50%, and 90% in order.\nSummary',
      'format': 'text',
      'files': [
        {'type': 'text/markdown', 'data': 'QQ=='},
        {'type': 'image/png', 'data': 'QQ=='},
        {'type': 'image/jpeg', 'data': 'QQ=='},
        {'type': 'image/jpeg', 'data': 'Qg=='},
        {'type': 'image/jpeg', 'data': 'Qw=='},
        {'type': 'application/pdf', 'data': 'QQ=='},
      ],
    });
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
    'missing phone token and chat mentions fail before HTTP, LAN denial is explicit',
    () async {
      var count = 0;
      final service = QwenService(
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
