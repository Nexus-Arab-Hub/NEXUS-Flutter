import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/assistant_screen.dart';
import 'package:nexus/services/assistant_attachment.dart';
import 'package:nexus/services/assistant_service.dart';
import 'package:nexus/services/qwen_service.dart';

ChatConversation chat(String id, String name, ChatType type) =>
    ChatConversation(
      id: id,
      name: name,
      type: type,
      avatarUrl: '',
      lastMessage: 'private preview',
      timestamp: DateTime(2026),
      unreadCount: 0,
      isOnline: false,
    );

ChatConversation directChat(
  String id, {
  required String peerId,
  required String peerName,
  String username = '',
  String rawName = '',
}) => ChatConversation(
  id: id,
  name: rawName,
  type: ChatType.direct,
  avatarUrl: '',
  lastMessage: 'old message',
  timestamp: DateTime(2026, 11, 18),
  unreadCount: 0,
  isOnline: false,
  members: [
    const ChatMember(
      userId: 'me',
      username: 'me',
      displayName: 'Me',
      avatarUrl: '',
      role: ConversationRole.member,
      isMe: true,
    ),
    ChatMember(
      userId: peerId,
      username: username,
      displayName: peerName,
      avatarUrl: '',
      role: ConversationRole.member,
    ),
  ],
);

class MentionTestService extends AssistantService {
  @override
  bool get supportsChatMentions => true;

  @override
  Future<AssistantReply> send({
    required String prompt,
    required Iterable<String> conversationIds,
    String? sessionId,
    List<AssistantAttachment> attachments = const [],
    void Function(String)? onPartial,
    void Function(String)? onStatus,
  }) async => throw StateError('Unexpected request in a mention picker test');

  @override
  void dispose() {}
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('plus attaches a file, cycles status and renders partial text', (
    tester,
  ) async {
    Stream<List<int>> chunks() async* {
      await Future<void>.delayed(const Duration(milliseconds: 4100));
      yield utf8.encode('event: delta\ndata: {"text":"Partial"}\n\n');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      yield utf8.encode(
        'event: delta\ndata: {"text":" answer"}\n\nevent: done\ndata: {"reusable":false}\n\n',
      );
    }

    final service = QwenService(
      client: MockClient.streaming((request, body) async {
        final obj = jsonDecode(await body.bytesToString());
        expect(obj['files'].single, {'type': 'text/plain', 'data': 'RHJhZnQ='});
        return http.StreamedResponse(chunks(), 200);
      }),
    );
    await service.saveToken('test');
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AssistantScreen(
          service: service,
          pickAttachments: (source) async {
            expect(source, AssistantSource.file);
            return [
              AssistantAttachment('plan.txt', 'text/plain', [
                Uint8List.fromList(utf8.encode('Draft')),
              ]),
            ];
          },
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Document'));
    await tester.pumpAndSettle();
    expect(find.text('plan.txt'), findsOneWidget);
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(find.text('Sending…'), findsOneWidget);
    expect(find.byKey(const ValueKey('assistant-typing')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('assistant-composer')),
        matching: find.byType(LinearProgressIndicator),
      ),
      findsNothing,
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Thinking…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Partial'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Partial answer'), findsOneWidget);
  });

  testWidgets('Moltaqa saves the phone token before sending', (tester) async {
    final requests = <http.Request>[];
    final service = QwenService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          'event: delta\ndata: {"text":"OK"}\n\nevent: done\ndata: {"reusable":false}\n\n',
          200,
        );
      }),
    );
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AssistantScreen(service: service)),
    );
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    expect(find.textContaining('over HTTPS'), findsOneWidget);
    final key = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(key).obscureText, isTrue);
    await tester.enterText(key, 'test-only');
    await tester.tap(find.text('Save token'));
    await tester.pumpAndSettle();
    expect(requests.first.headers['Authorization'], 'Bearer test-only');
    expect(find.text('OK'), findsOneWidget);
  });

  testWidgets('typing @ and choosing a mention keeps composer focus', (
    tester,
  ) async {
    final service = MentionTestService();
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AssistantScreen(
          service: service,
          loadChats: () async => [chat('1', 'Sara', ChatType.direct)],
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Hello @');
    await tester.pumpAndSettle();
    expect(find.text('Sara'), findsOneWidget);
    final composer = tester.element(find.byType(TextField));
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    await tester.tap(find.text('Sara'));
    await tester.pumpAndSettle();
    expect(find.text('Sara'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    expect(identical(tester.element(find.byType(TextField)), composer), isTrue);
  });

  testWidgets(
    'mention search finds old chats by name or handle once with peer identity',
    (tester) async {
      final service = MentionTestService();
      addTearDown(service.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: AssistantScreen(
            service: service,
            loadChats: () async => [
              directChat(
                'old-chat',
                peerId: 'osama-id',
                peerName: 'Osama Jhin Ladin',
                username: 'osama',
                rawName: 'Gamal Asran',
              ),
              directChat(
                'amgad-chat',
                peerId: 'amgad-id',
                peerName: 'Amgad',
                username: 'amgad',
                rawName: 'Gamal Asran',
              ),
            ],
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'hi @os');
      await tester.pumpAndSettle();
      expect(find.text('Osama Jhin Ladin'), findsOneWidget);
      expect(find.text('@osama'), findsOneWidget);
      expect(find.byType(ListTile), findsOneWidget);
      expect(find.text('Gamal Asran'), findsNothing);
      expect(find.text('Amgad'), findsNothing);

      await tester.enterText(find.byType(TextField), 'hi @osama');
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsOneWidget);
      expect(find.text('Osama Jhin Ladin'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'hi @gamal');
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNothing);
      expect(find.text('No matching chats'), findsOneWidget);
    },
  );

  testWidgets('assistant replies render markdown bold and lists', (
    tester,
  ) async {
    final service = QwenService(
      client: MockClient(
        (_) async => http.Response(
          'event: delta\ndata: {"text":"**Bold** and *italic*\\n\\n- item one [source](https://example.com/a)"}\n\nevent: done\ndata: {"reusable":false}\n\n',
          200,
        ),
      ),
    );
    await service.saveToken('test');
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AssistantScreen(service: service)),
    );
    await tester.enterText(find.byType(TextField), 'show formatting');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.textContaining('**'), findsNothing);
    expect(find.text('•'), findsOneWidget);
    expect(
      find.textContaining('item one source (https://example.com/a)'),
      findsOneWidget,
    );
    final bold = <TextSpan>[];
    for (final widget in tester.widgetList<SelectableText>(
      find.byType(SelectableText),
    )) {
      widget.textSpan?.visitChildren((span) {
        if (span is TextSpan &&
            span.text == 'Bold' &&
            span.style?.fontWeight == FontWeight.w700) {
          bold.add(span);
        }
        return true;
      });
    }
    expect(bold, isNotEmpty);
  });

  testWidgets(
    'retry keeps a reusable session, while expiry and reset start fresh',
    (tester) async {
      final requests = <http.Request>[];
      final service = QwenService(
        client: MockClient((request) async {
          requests.add(request);
          return switch (requests.length) {
            2 => http.Response(
              'event: error\ndata: {"message":"Session is busy"}\n\n',
              200,
            ),
            4 => http.Response(
              'event: error\ndata: {"message":"Unknown or expired session"}\n\n',
              200,
            ),
            _ => http.Response.bytes(
              utf8.encode(
                'event: delta\ndata: {"text":"أهلا"}\n\n'
                'event: done\ndata: {"sessionId":"thread","reusable":true}\n\n',
              ),
              200,
            ),
          };
        }),
      );
      await service.saveToken('test');
      addTearDown(service.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: AssistantScreen(
            service: service,
            loadChats: () async =>
                throw StateError('The deployed endpoint has no mentions'),
          ),
        ),
      );

      Future<void> send(String prompt) async {
        await tester.enterText(find.byType(TextField), prompt);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Send'));
        await tester.pumpAndSettle();
      }

      Future<void> retry() async {
        await tester.tap(find.byTooltip('Retry'));
        await tester.pumpAndSettle();
      }

      await send('Hello @Sara');
      expect(jsonDecode(requests.single.body), {
        'text': 'Hello @Sara',
        'format': 'text',
      });
      await send('Follow up');
      expect(find.textContaining('still processing'), findsOneWidget);
      expect(find.text('Follow up'), findsOneWidget);
      await retry();
      expect(requests[2].body, requests[1].body);
      expect(jsonDecode(requests[2].body)['sessionId'], 'thread');

      await send('Another follow-up');
      expect(find.textContaining('session expired'), findsOneWidget);
      expect(jsonDecode(requests[3].body)['sessionId'], 'thread');
      await retry();
      expect(jsonDecode(requests[4].body), isNot(contains('sessionId')));

      await tester.tap(find.byTooltip('New conversation'));
      await tester.pumpAndSettle();
      expect(find.text('أهلا'), findsNothing);
      await send('Hello');
      expect(jsonDecode(requests.last.body), isNot(contains('sessionId')));
    },
  );
}
