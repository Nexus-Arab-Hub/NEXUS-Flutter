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
    final service = QwenService(
      client: MockClient((_) async => http.Response('', 500)),
    );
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
      final service = QwenService(
        client: MockClient((_) async => http.Response('', 500)),
      );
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
          'event: delta\ndata: {"text":"**Bold** and *italic*\\n\\n- item one"}\n\nevent: done\ndata: {"reusable":false}\n\n',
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
    expect(find.text('item one'), findsOneWidget);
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
    'send only selected IDs, preserve failed draft, and continue privately',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({'access_token': 'test'});
      final requests = <http.Request>[];
      final service = AssistantService(
        client: MockClient((request) async {
          requests.add(request);
          if (requests.length == 1) return http.Response('error', 503);
          return http.Response.bytes(
            utf8.encode('{"reply":"أهلا","session_id":"thread"}'),
            200,
          );
        }),
      );
      addTearDown(service.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: AssistantScreen(
            service: service,
            loadChats: () async => [
              chat('1', 'Sara', ChatType.direct),
              chat('2', 'Design', ChatType.group),
              chat('3', 'Other', ChatType.group),
            ],
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tester.enterText(find.byType(TextField), 'Summary @');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Summary @sar');
      await tester.pumpAndSettle();
      expect(find.text('Design'), findsNothing);
      await tap(find.text('Sara'));
      await tester.enterText(find.byType(TextField), 'Summary @');
      await tester.pumpAndSettle();
      await tap(find.text('Design'));
      await tester.enterText(find.byType(TextField), 'Summary @');
      await tester.pumpAndSettle();
      await tap(find.text('Other'));
      tester
          .widget<InputChip>(find.widgetWithText(InputChip, '@Other'))
          .onDeleted!();
      await tester.pump();
      await tap(find.byTooltip('Send'));
      expect(find.text('@Sara'), findsOneWidget);
      expect(find.text('@Design'), findsOneWidget);
      await tap(find.byTooltip('Retry'));
      expect(find.text('أهلا'), findsOneWidget);
      expect(requests.first.headers['Authorization'], 'Bearer test');
      expect(requests.first.url.path, '/api/v1/assistant/chat');
      expect(requests.first.body, requests.last.body);
      expect(jsonDecode(requests.last.body), {
        'prompt': 'Summary',
        'utc_offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
        'context': {
          'conversation_ids': ['1', '2'],
        },
      });
      await tester.enterText(find.byType(TextField), 'Follow up');
      await tester.pump();
      await tap(find.byTooltip('Send'));
      expect(jsonDecode(requests.last.body), {
        'prompt': 'Follow up',
        'session_id': 'thread',
        'context': {'conversation_ids': []},
      });
      await tap(find.byTooltip('New conversation'));
      expect(find.text('أهلا'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tap(find.byTooltip('Send'));
      expect(jsonDecode(requests.last.body), isNot(contains('session_id')));
    },
  );
}
