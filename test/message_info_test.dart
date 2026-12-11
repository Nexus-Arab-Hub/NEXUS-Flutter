import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/message_receipts_dao.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/message_info_screen.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/swipe_to_reply.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ChatMessage _mine({int? seqId = 5, bool isMe = true}) => ChatMessage(
  localId: 'm$seqId',
  conversationId: 'c1',
  senderId: isMe ? 'me' : 'u1',
  senderName: isMe ? 'Me' : 'Sara',
  isMe: isMe,
  kind: ChatMessageKind.text,
  text: 'Meeting at 10',
  status: ChatMessageStatus.delivered,
  seqId: seqId,
  createdAt: DateTime(2026, 12, 9, 9),
);

ChatMember _member(String id, String name) => ChatMember(
  userId: id,
  username: id,
  displayName: name,
  avatarUrl: '',
  role: ConversationRole.member,
);

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

String _jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

void main() {
  group('receipts lookup', () {
    late Database db;
    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({
        'access_token': _jwtFor('me'),
        'user_id': 'me',
      });
      sqfliteFfiInit();
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: AppDatabase.schemaVersion,
          singleInstance: false,
          onConfigure: AppDatabase.configureConnection,
          onCreate: (db, v) => AppDatabase.createSchema(db),
        ),
      );
      AppDatabase.instance.attachDatabaseForTesting(db, 'me');
      await db.insert('conversations', {
        'id': 'c1',
        'type': 'GROUP',
        'created_at': '2026-12-09T08:00:00Z',
      });
      Future<void> row(int seq, String user, String? d, String? r) =>
          db.insert('message_receipts', {
            'conversation_id': 'c1',
            'seq_id': seq,
            'user_id': user,
            'delivered_at': d,
            'read_at': r,
          });
      // u1 read 5 at 10:05; u2 only delivered 5; u3's cursor passed 5
      // later (row for 7 only); u4 nothing.
      await row(5, 'u1', '2026-12-09T10:00:00Z', '2026-12-09T10:05:00Z');
      await row(5, 'u2', '2026-12-09T10:01:00Z', null);
      await row(7, 'u3', '2026-12-09T11:00:00Z', '2026-12-09T11:30:00Z');
      await row(3, 'u4', '2026-12-09T09:00:00Z', null);
    });
    tearDown(() => db.close());

    test('per member: own row first, a later cursor counts too', () async {
      final r = await const MessageReceiptsDao().getMessageReceipts('c1', 5);
      expect(r.keys.toSet(), {'u1', 'u2', 'u3'});
      expect(r['u1']!.readAt, DateTime.utc(2026, 12, 9, 10, 5));
      expect(r['u1']!.deliveredAt, DateTime.utc(2026, 12, 9, 10));
      expect(r['u2']!.readAt, isNull);
      expect(r['u2']!.deliveredAt, DateTime.utc(2026, 12, 9, 10, 1));
      expect(r['u3']!.readAt, DateTime.utc(2026, 12, 9, 11, 30));
    });
  });

  group('swipe', () {
    testWidgets('swiping left on my message opens info, right replies', (
      tester,
    ) async {
      var info = 0, reply = 0;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: SwipeToReply(
              onReply: () => reply++,
              onInfo: () => info++,
              child: const SizedBox(
                key: ValueKey('content'),
                width: 300,
                height: 60,
              ),
            ),
          ),
        ),
      );
      await tester.drag(
        find.byKey(const ValueKey('content')),
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      expect((info, reply), (1, 0));
      await tester.drag(
        find.byKey(const ValueKey('content')),
        const Offset(120, 0),
      );
      await tester.pumpAndSettle();
      expect((info, reply), (1, 1));
    });

    testWidgets('only my sent messages offer info on swipe', (tester) async {
      Future<int> swipe(ChatMessage m) async {
        var info = 0;
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: ConversationMessageBubble(
                message: m,
                isHighlighted: false,
                searchQuery: '',
                onRetry: () {},
                onReply: () {},
                onInfo: () => info++,
              ),
            ),
          ),
        );
        await tester.drag(find.text('Meeting at 10', findRichText: true), const Offset(-150, 0));
        await tester.pumpAndSettle();
        return info;
      }

      expect(await swipe(_mine()), 1);
      expect(await swipe(_mine(isMe: false)), 0);
      expect(await swipe(_mine(seqId: null)), 0);
    });
  });

  group('screen', () {
    final members = [
      _member('u1', 'Sara Ahmed'),
      _member('u2', 'Omar Ali'),
      _member('u3', 'Mona Adel'),
    ];

    testWidgets('group: read by, delivered to, remaining; updates live', (
      tester,
    ) async {
      final changes = StreamController<void>.broadcast();
      addTearDown(changes.close);
      var receipts = <String, MessageReceiptTimes>{
        'u1': (
          deliveredAt: DateTime.utc(2026, 12, 9, 10),
          readAt: DateTime.utc(2026, 12, 9, 10, 5),
        ),
        'u2': (deliveredAt: DateTime.utc(2026, 12, 9, 10, 1), readAt: null),
      };
      await tester.pumpWidget(
        _app(
          MessageInfoScreen(
            message: _mine(),
            preview: const Text('preview'),
            isGroup: true,
            members: members,
            loadReceipts: () async => receipts,
            changes: changes.stream,
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder inSection(String section, String name) => find.descendant(
        of: find.byKey(ValueKey(section)),
        matching: find.text(name),
      );
      expect(find.text('Message info'), findsOneWidget);
      expect(inSection('info-read-by', 'Sara Ahmed'), findsOneWidget);
      expect(inSection('info-delivered-to', 'Omar Ali'), findsOneWidget);
      expect(inSection('info-remaining', 'Mona Adel'), findsOneWidget);
      expect(find.text('Remaining 1'), findsOneWidget);

      // Mona reads it while the screen is open.
      receipts = {
        ...receipts,
        'u3': (
          deliveredAt: DateTime.utc(2026, 12, 9, 12),
          readAt: DateTime.utc(2026, 12, 9, 12),
        ),
      };
      changes.add(null);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(inSection('info-read-by', 'Mona Adel'), findsOneWidget);
      expect(find.byKey(const ValueKey('info-remaining')), findsNothing);
    });

    testWidgets('direct chat: read and delivered rows', (tester) async {
      await tester.pumpWidget(
        _app(
          MessageInfoScreen(
            message: _mine(),
            preview: const Text('preview'),
            isGroup: false,
            members: [members.first],
            loadReceipts: () async => {
              'u1': (deliveredAt: DateTime.utc(2026, 12, 9, 10), readAt: null),
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('info-read')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('info-read')),
          matching: find.text('Not yet'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('info-delivered')), findsOneWidget);
    });

    testWidgets('my read receipts off: no "Read by", a note instead', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          MessageInfoScreen(
            message: _mine(),
            preview: const Text('preview'),
            isGroup: true,
            members: members,
            readReceiptsEnabled: false,
            loadReceipts: () async => {
              'u1': (
                deliveredAt: DateTime.utc(2026, 12, 9, 10),
                readAt: DateTime.utc(2026, 12, 9, 10, 5),
              ),
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('info-read-by')), findsNothing);
      expect(find.byKey(const ValueKey('info-receipts-off')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('info-delivered-to')),
          matching: find.text('Sara Ahmed'),
        ),
        findsOneWidget,
      );
    });
  });
}
