import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/message_receipts_dao.dart';
import 'package:nexus/local_storage/models/message_receipt_row.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/message_info_screen.dart';
import 'package:nexus/utils/date_formatting.dart';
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
  test('yesterday is yesterday when the clocks change', () async {
    await initializeDateFormatting();
    // Egypt: 24 April 2026 has 23 hours, 29 October 25. Elsewhere these are
    // plain days, and the words are the same.
    for (final (month, day) in [(4, 23), (4, 24), (4, 25), (10, 29), (10, 30)]) {
      final now = DateTime(2026, month, day, 1, 30);
      for (final hour in [1, 12, 23]) {
        final before = DateTime(2026, month, day - 1, hour, 30);
        final next = DateTime(2026, month, day + 1, hour, 30);
        final at = '$month/$day, $hour:30';
        for (final code in ['en', 'ar']) {
          final l10n = lookupAppLocalizations(Locale(code));
          expect(
            messageInfoTime(before.toUtc(), l10n, now: now),
            startsWith('${l10n.messageInfoYesterday}, '),
            reason: at,
          );
          expect(
            formatChatListTime(before, l10n, now: now),
            l10n.timeYesterday,
            reason: at,
          );
        }
        expect(dueDay(before, now: now), DueDay.yesterday, reason: at);
        expect(dueDay(next, now: now), DueDay.tomorrow, reason: at);
      }
    }
  });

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
      expect((r['u1']!.readInferred, r['u1']!.deliveredInferred), (false, false));
      expect(r['u3']!.readInferred, isTrue, reason: "a later message's time");
    });

    group('what the times are worth', () {
      const dao = MessageReceiptsDao();
      setUp(() async {
        await db.delete('message_receipts');
        await db.insert('messages', {
          'local_id': 'm5',
          'conversation_id': 'c1',
          'sender_id': 'me',
          'seq_id': 5,
          'text': 'hi',
          'status': 'SENT',
          'created_at': '2026-12-09T09:00:00Z',
          'updated_at': '2026-12-09T09:00:00Z',
        });
      });
      Future<MessageReceiptTimes> of() async =>
          (await dao.getMessageReceipts('c1', 5))['u1']!;
      Future<void> delivered({bool inferred = false}) =>
          dao.markDeliveredByMember(
            conversationId: 'c1',
            upToSeqId: 5,
            memberId: 'u1',
            ownSenderId: 'me',
            inferred: inferred,
          );
      Future<void> read() => dao.applyMemberReadReceiptTransaction(
        conversationId: 'c1',
        memberId: 'u1',
        seqId: 5,
        ownSenderId: 'me',
      );

      test('seen live, one after the other: both exact and apart', () async {
        await delivered();
        await Future<void>.delayed(const Duration(milliseconds: 5));
        await read();
        final r = await of();
        expect(r.readAt!.isAfter(r.deliveredAt!), isTrue);
        expect((r.deliveredInferred, r.readInferred), (false, false));
      });

      test('a read with no delivery before it: only the read is exact, and '
          'a repeat changes nothing', () async {
        await read();
        final first = await of();
        expect((first.deliveredInferred, first.readInferred), (true, false));
        await delivered();
        await read();
        final again = await of();
        expect(again.readAt, first.readAt);
        expect(again.deliveredInferred, isTrue);
      });

      test('found out in a sync: neither is exact', () async {
        await dao.translateReadCursorToReceiptsTx(
          executor: db,
          conversationId: 'c1',
          peerUserId: 'u1',
          ownSenderId: 'me',
          lastReadSeqId: 5,
          inferred: true,
        );
        final r = await of();
        expect((r.deliveredInferred, r.readInferred), (true, true));
      });

      test('the upgrade marks delivery times copied from the read', () async {
        await db.execute('DROP TABLE message_receipts');
        await db.execute(
          'CREATE TABLE message_receipts (conversation_id TEXT, '
          'seq_id INTEGER, user_id TEXT, delivered_at TEXT, read_at TEXT)',
        );
        for (final (user, d) in [('u1', '10:05'), ('u2', '10:00')]) {
          await db.insert('message_receipts', {
            'conversation_id': 'c1',
            'seq_id': 5,
            'user_id': user,
            'delivered_at': '2026-12-09T$d:00Z',
            'read_at': '2026-12-09T10:05:00Z',
          });
        }
        await AppDatabase.upgradeSchema(db, 12);
        final r = await dao.getMessageReceipts('c1', 5);
        expect(r['u1']!.deliveredInferred, isTrue);
        expect(r['u2']!.deliveredInferred, isFalse);
        expect(r['u2']!.readAt, DateTime.utc(2026, 12, 9, 10, 5));
      });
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
        'u1': MessageReceiptTimes(
          deliveredAt: DateTime.utc(2026, 12, 9, 10),
          readAt: DateTime.utc(2026, 12, 9, 10, 5),
        ),
        'u2': MessageReceiptTimes(deliveredAt: DateTime.utc(2026, 12, 9, 10, 1), readAt: null),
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
        'u3': MessageReceiptTimes(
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
              'u1': MessageReceiptTimes(deliveredAt: DateTime.utc(2026, 12, 9, 10), readAt: null),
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

    Future<void> show(
      WidgetTester tester,
      MessageReceiptTimes receipt, {
      bool group = false,
      bool mineOn = true,
    }) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _app(
          MessageInfoScreen(
            message: _mine(),
            preview: const Text('preview'),
            isGroup: group,
            members: group ? members : [members.first],
            readReceiptsEnabled: mineOn,
            loadReceipts: () async => {'u1': receipt},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder inRow(String key, Pattern text) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.textContaining(text),
    );
    final delivered = DateTime.utc(2026, 12, 9, 10);
    final read = DateTime.utc(2026, 12, 9, 10, 5);

    testWidgets('an inferred time is never shown as the real one', (
      tester,
    ) async {
      await show(
        tester,
        MessageReceiptTimes(deliveredAt: delivered, readAt: read),
      );
      expect(inRow('info-read', 'Before'), findsNothing);
      expect(inRow('info-read', ':05'), findsOneWidget);
      expect(inRow('info-delivered', ':00'), findsOneWidget);

      await show(
        tester,
        MessageReceiptTimes(
          deliveredAt: read,
          readAt: read,
          deliveredInferred: true,
        ),
      );
      expect(inRow('info-read', ':05'), findsOneWidget);
      expect(inRow('info-delivered', 'Time unavailable'), findsOneWidget);

      await show(
        tester,
        MessageReceiptTimes(
          deliveredAt: read,
          readAt: read,
          deliveredInferred: true,
          readInferred: true,
        ),
      );
      expect(inRow('info-read', 'Before'), findsOneWidget);

      await show(
        tester,
        MessageReceiptTimes(deliveredAt: read, deliveredInferred: true),
      );
      expect(inRow('info-delivered', 'Before'), findsOneWidget);
    });

    testWidgets('delivered but not read: says their receipts may be off', (
      tester,
    ) async {
      final note = find.byKey(const ValueKey('info-peer-may-hide'));
      await show(tester, MessageReceiptTimes(deliveredAt: delivered));
      expect(note, findsOneWidget);
      expect(find.textContaining('Sara Ahmed'), findsOneWidget);
      await show(tester, const MessageReceiptTimes());
      expect(note, findsNothing, reason: 'not even delivered yet');
      await show(
        tester,
        MessageReceiptTimes(deliveredAt: delivered, readAt: read),
      );
      expect(note, findsNothing);
      await show(
        tester,
        group: true,
        MessageReceiptTimes(deliveredAt: delivered),
      );
      expect(note, findsNothing);
    });

    testWidgets('my receipts off: a direct chat hides the read and its time; '
        'a group shows it, as its ticks do', (tester) async {
      final receipt = MessageReceiptTimes(
        deliveredAt: read,
        readAt: read,
        deliveredInferred: true,
      );
      await show(tester, receipt, mineOn: false);
      expect(find.byKey(const ValueKey('info-read')), findsNothing);
      expect(find.byKey(const ValueKey('info-receipts-off')), findsOneWidget);
      expect(find.textContaining(':05'), findsNothing);
      expect(inRow('info-delivered', 'Time unavailable'), findsOneWidget);

      await show(tester, receipt, group: true, mineOn: false);
      expect(inRow('info-read-by', 'Sara Ahmed'), findsOneWidget);
      expect(find.byKey(const ValueKey('info-receipts-off')), findsNothing);
    });
  });
}
