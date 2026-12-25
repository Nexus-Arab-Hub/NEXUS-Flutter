// Formatted messages in the real chat screen, one-to-one and group: written,
// sent, received, edited, copied and read again after reopening.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/message_text_style.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const me = '11111111-1111-4111-8111-111111111111';
const sara = '22222222-2222-4222-8222-222222222222';
const omar = '33333333-3333-4333-8333-333333333333';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

class OfflineConnectivity implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => false;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

/// The real service without a server. Edits are kept instead of sent.
class LocalChatService extends ChatService {
  LocalChatService({
    required http.Client super.client,
    required WorkspaceService super.workspace,
    required AuthSession super.authSession,
    required super.connectivityFactory,
    required super.webSocketConnector,
  });
  final edits = <String>[];
  @override
  Future<void> editMessage({
    required String conversationId,
    required int seqId,
    required String text,
  }) async => edits.add(text);
}

const theirs = '**مهم**: *بكرة*\n- `flutter test`\n> __ok__ ~~no~~';
const theirsShown = 'مهم: بكرة\n• flutter test\nok no';
const mine = '**old** *text*';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  for (final group in [false, true]) {
    testWidgets(group ? 'in a group' : 'one to one', (tester) async {
      late Database db;
      late LocalChatService service;
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor(me)});
      ChatService.clearAllCachedIdentities();
      final messenger = tester.binding.defaultBinaryMessenger;
      for (final name in [
        'xyz.luan/audioplayers',
        'xyz.luan/audioplayers.global',
        'com.llfbandit.record/messages',
        'dexterous.com/flutter/local_notifications',
      ]) {
        messenger.setMockMethodCallHandler(
          MethodChannel(name),
          (_) async => null,
        );
      }
      var copied = '';
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exception is MissingPluginException) return;
        originalOnError?.call(details);
      };
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);

      final people = [me, sara, if (group) omar];
      await tester.runAsync(() async {
        db = await databaseFactoryFfi.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: AppDatabase.schemaVersion,
            singleInstance: false,
            onConfigure: AppDatabase.configureConnection,
            onCreate: (db, v) => AppDatabase.createSchema(db),
          ),
        );
        AppDatabase.instance.attachDatabaseForTesting(db, me);
        await db.insert('conversations', {
          'id': 'c1',
          'type': group ? 'GROUP' : 'DIRECT',
          'title': 'Sara Ahmed',
          'created_at': '2026-10-16T09:00:00Z',
        });
        for (final user in people) {
          await db.insert('conversation_members', {
            'conversation_id': 'c1',
            'user_id': user,
            'role': 'MEMBER',
            'joined_at': '2026-10-16T09:00:00Z',
          });
        }
        final now = DateTime.now().toUtc();
        for (final (seq, sender, text) in [(1, sara, theirs), (2, me, mine)]) {
          final at = now
              .subtract(Duration(seconds: 60 - seq))
              .toIso8601String();
          await db.insert('messages', {
            'local_id': 'm$seq',
            'conversation_id': 'c1',
            'sender_id': sender,
            'seq_id': seq,
            'text': text,
            'status': 'DELIVERED',
            'created_at': at,
            'updated_at': at,
          });
        }
        final client = MockClient((_) => throw http.ClientException('offline'));
        service = LocalChatService(
          client: client,
          workspace: WorkspaceService(client: client),
          authSession: AuthSession(() async {}),
          connectivityFactory: () => OfflineConnectivity(),
          webSocketConnector: (url, headers) =>
              Future<WebSocket>.error(const SocketException('offline')),
        );
      });

      Future<void> settle([int steps = 30]) async {
        for (var i = 0; i < steps; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      Future<void> open(int time) async {
        await tester.pumpWidget(
          MaterialApp(
            home: ChatDetailScreen(
              key: ValueKey(time),
              service: service,
              chat: ChatConversation(
                id: 'c1',
                name: 'Sara Ahmed',
                avatarUrl: '',
                lastMessage: '',
                timestamp: DateTime(2026, 10, 16),
                unreadCount: 0,
                isOnline: false,
                type: group ? ChatType.group : ChatType.direct,
                members: [
                  for (final who in people)
                    ChatMember(
                      userId: who,
                      username: '',
                      displayName: 'Person',
                      avatarUrl: '',
                      role: ConversationRole.member,
                      isMe: who == me,
                    ),
                ],
              ),
            ),
          ),
        );
        await settle();
      }

      List<String> shown() => [
        for (final text in tester.widgetList<RichText>(
          find.descendant(
            of: find.byType(ConversationMessageBubble),
            matching: find.byType(RichText),
          ),
        ))
          text.text.toPlainText(),
      ];
      TextEditingController box() =>
          tester.widget<TextField>(find.byType(TextField)).controller!;

      await open(1);
      final atOpen = shown();

      // Written with the shortcut, over several lines, then sent.
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      final started = box().text;
      final formatsWhileTyping = box() is MessageTextController;
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '**new**\nسطر *تاني* **open',
          selection: TextSelection.collapsed(offset: 25),
        ),
      );
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await settle();
      final afterSend = shown();
      late List<Map<String, Object?>> saved;
      await tester.runAsync(() async {
        saved = await db.query('messages', where: 'seq_id IS NULL');
      });

      // Copying keeps what was written; editing starts from it.
      Finder bubble(String id) => find.byWidgetPredicate(
        (w) => w is ConversationMessageBubble && w.message.localId == id,
      );
      Future<void> choose(String id, List<String> path) async {
        await tester.longPress(bubble(id));
        await settle(20);
        for (final name in path) {
          final button = find.byTooltip(name);
          await tester.tap(
            button.evaluate().isEmpty ? find.text(name).last : button,
          );
          await settle(20);
        }
      }

      await choose('m1', ['Copy text']);
      await choose('m2', ['More actions', 'Edit']);
      final editing = box().text;
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '~~old~~ `x`',
          selection: TextSelection.collapsed(offset: 11),
        ),
      );
      await tester.pump();
      await tester.tap(find.byIcon(Icons.check_rounded));
      await settle();

      await open(2);
      final reopened = shown();
      final errors = tester.takeException();
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await service.dispose();
        await db.close();
      });
      await tester.pump(const Duration(minutes: 2));
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      FlutterError.onError = originalOnError;

      expect(atOpen, containsAll([theirsShown, 'old text']));
      expect(started, '****');
      expect(formatsWhileTyping, isTrue);
      expect(afterSend, contains('new\nسطر تاني **open'));
      expect(saved.single['text'], '**new**\nسطر *تاني* **open');
      expect(copied, theirs);
      expect(editing, mine);
      expect(service.edits, ['~~old~~ `x`']);
      expect(
        reopened,
        containsAll([theirsShown, 'new\nسطر تاني **open']),
      );
      expect(errors, isNull);
    });
  }
}
