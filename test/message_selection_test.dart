// Selecting messages by long press, and forwarded messages, in the real chat
// screen: one-to-one and group, every kind of message.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/messages_dao.dart';
import 'package:nexus/local_storage/models/message_row.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const me = '11111111-1111-4111-8111-111111111111';
const sara = '22222222-2222-4222-8222-222222222222';
const omar = '33333333-3333-4333-8333-333333333333';
final en = lookupAppLocalizations(const Locale('en'));
final ar = lookupAppLocalizations(const Locale('ar'));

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

/// The real service, with live events sent by the test.
class LiveChatService extends ChatService {
  LiveChatService({
    required http.Client super.client,
    required WorkspaceService super.workspace,
    required AuthSession super.authSession,
    required super.connectivityFactory,
    required super.webSocketConnector,
  });
  final live = StreamController<Map<String, dynamic>>.broadcast();
  @override
  Stream<Map<String, dynamic>> get frames => live.stream;
}

typedef Sent = ({
  String from,
  String text,
  String? asset,
  String mime,
  bool forwarded,
});
Sent text(String from, String text, {bool forwarded = false}) =>
    (from: from, text: text, asset: null, mime: '', forwarded: forwarded);
Sent file(String from, String name, String mime, {bool forwarded = false}) =>
    (from: from, text: name, asset: name, mime: mime, forwarded: forwarded);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late LiveChatService service;
  void Function(FlutterErrorDetails)? originalOnError;

  Future<void> settle(WidgetTester tester, [int steps = 12]) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> start(WidgetTester tester, List<Sent> messages) async {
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
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception is MissingPluginException) return;
      originalOnError?.call(details);
    };
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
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
      for (final (id, type, title, people) in [
        ('c1', 'DIRECT', 'Sara', [me, sara]),
        ('g1', 'GROUP', 'Team', [me, sara, omar]),
      ]) {
        await db.insert('conversations', {
          'id': id,
          'type': type,
          'title': title,
          'created_at': '2026-10-16T09:00:00Z',
        });
        for (final user in people) {
          await db.insert('conversation_members', {
            'conversation_id': id,
            'user_id': user,
            'role': 'MEMBER',
            'joined_at': '2026-10-16T09:00:00Z',
          });
        }
        for (final (i, m) in messages.indexed) {
          final asset = m.asset == null ? null : '$id-${m.asset}';
          await db.insert('messages', {
            'local_id': '$id-m${i + 1}',
            'conversation_id': id,
            'sender_id': m.from,
            'seq_id': i + 1,
            'text': m.text,
            'asset_id': asset,
            'status': 'DELIVERED',
            'is_forwarded': m.forwarded ? 1 : 0,
            'created_at': '2026-10-16T09:00:0${i}Z',
            'updated_at': '2026-10-16T09:00:0${i}Z',
          });
          if (asset != null) {
            await db.insert('asset_cache', {
              'asset_id': asset,
              'file_name': m.text,
              'mime_type': m.mime,
              'size_bytes': 1000,
              'download_state': 'NOT_DOWNLOADED',
            });
          }
        }
      }
      final client = MockClient((_) => throw http.ClientException('offline'));
      service = LiveChatService(
        client: client,
        workspace: WorkspaceService(client: client),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => OfflineConnectivity(),
        webSocketConnector: (url, headers) =>
            Future<WebSocket>.error(const SocketException('offline')),
      );
    });
  }

  ChatConversation chat(String id) => ChatConversation(
    id: id,
    name: id == 'c1' ? 'Sara' : 'Team',
    avatarUrl: '',
    lastMessage: '',
    timestamp: DateTime(2026, 10, 16),
    unreadCount: 0,
    isOnline: false,
    type: id == 'c1' ? ChatType.direct : ChatType.group,
    members: [
      for (final who in [me, sara, if (id != 'c1') omar])
        ChatMember(
          userId: who,
          username: '',
          displayName: who == me ? 'Manal' : 'Person',
          avatarUrl: '',
          role: ConversationRole.member,
          isMe: who == me,
        ),
    ],
  );

  Future<void> open(
    WidgetTester tester,
    String id, {
    Locale locale = const Locale('en'),
    Key? key,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ChatDetailScreen(key: key, chat: chat(id), service: service),
      ),
    );
    await settle(tester, 30);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await service.live.close();
      await service.dispose();
      await db.close();
    });
    await tester.pump(const Duration(minutes: 2));
    FlutterError.onError = originalOnError;
  }

  /// Runs [body] and always closes what it opened, so that a failure shows
  /// itself and not the timers left behind.
  void chatTest(
    String name,
    List<Sent> messages,
    Future<void> Function(WidgetTester tester) body,
  ) => testWidgets(name, (tester) async {
    await start(tester, messages);
    try {
      await body(tester);
      expect(tester.takeException(), isNull);
    } finally {
      await finish(tester);
    }
  });

  Finder bubble(String id) => find.byWidgetPredicate(
    (w) => w is ConversationMessageBubble && w.message.localId == id,
  );
  Finder body(String id) =>
      find.descendant(of: bubble(id), matching: find.byKey(messageBubbleKey));
  Set<String> selected(WidgetTester tester) => {
    for (final w in tester.widgetList<ConversationMessageBubble>(
      find.byType(ConversationMessageBubble),
    ))
      if (w.isSelected) w.message.localId,
  };
  bool selecting(WidgetTester tester) =>
      find.byTooltip(en.closeSelection).evaluate().isNotEmpty ||
      find.byTooltip(ar.closeSelection).evaluate().isNotEmpty;
  Future<void> press(WidgetTester tester, String id) async {
    await tester.longPressAt(tester.getCenter(body(id)));
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String id) async {
    await tester.tapAt(tester.getCenter(body(id)));
    await settle(tester, 4);
  }

  final three = [
    text(sara, 'one'),
    text(me, 'two'),
    text(sara, 'three'),
    text(me, 'four'),
  ];
  final bar = find.byKey(const ValueKey('reaction-picker'));

  for (final id in ['c1', 'g1']) {
    final where = id == 'c1' ? 'one to one' : 'group';
    chatTest('$where: a long press selects, taps add and remove, the last one '
        'ends it', three, (tester) async {
      await open(tester, id);
      expect(selecting(tester), isFalse);
      // Selected while the finger is still down.
      final finger = await tester.startGesture(
        tester.getCenter(body('$id-m2')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(selected(tester), {'$id-m2'});
      await finger.up();
      await settle(tester);
      expect(selected(tester), {'$id-m2'}, reason: 'lifting is not a tap');
      expect(find.text(en.selectedCount(1)), findsOneWidget);
      expect(bar, findsOneWidget);
      expect(find.byKey(const ValueKey('message-menu')), findsNothing);
      expect(find.byKey(const ValueKey('message-selected')), findsOneWidget);

      await tap(tester, '$id-m4');
      expect(selected(tester), {'$id-m2', '$id-m4'});
      expect(find.text(en.selectedCount(2)), findsOneWidget);
      expect(bar, findsNothing);
      await tap(tester, '$id-m3');
      expect(find.text(en.selectedCount(3)), findsOneWidget);
      await tap(tester, '$id-m2');
      expect(selected(tester), {'$id-m3', '$id-m4'});
      await tap(tester, '$id-m3');
      await tap(tester, '$id-m4');
      expect(selecting(tester), isFalse);
      expect(find.byKey(const ValueKey('message-not-selected')), findsNothing);
    });
  }

  chatTest('rapid taps and long presses never count one twice', three, (
    tester,
  ) async {
    await open(tester, 'c1');
    await press(tester, 'c1-m1');
    for (var i = 0; i < 5; i++) {
      await tester.tapAt(tester.getCenter(body('c1-m4')));
    }
    await settle(tester, 4);
    expect(selected(tester), {'c1-m1', 'c1-m4'});
    expect(find.text(en.selectedCount(2)), findsOneWidget);
    // Another long press while selecting is one tap.
    await press(tester, 'c1-m3');
    expect(selected(tester), {'c1-m1', 'c1-m3', 'c1-m4'});
  });

  chatTest('the ways out: the cross, Back; and what the bar offers', three, (
    tester,
  ) async {
    await open(tester, 'c1');
    await press(tester, 'c1-m2');
    for (final name in [
      en.reply,
      en.copyText,
      en.forwardAction,
      en.deleteMessage,
      en.moreActions,
    ]) {
      expect(find.byTooltip(name), findsOneWidget, reason: name);
    }
    await tester.tap(find.byTooltip(en.moreActions));
    await settle(tester);
    expect(find.text(en.edit), findsOneWidget);
    expect(find.text(en.messageInfo), findsOneWidget);
    expect(find.text(en.selectAction), findsNothing);
    await tester.tapAt(const Offset(5, 700));
    await settle(tester);

    await tap(tester, 'c1-m4');
    expect(find.byTooltip(en.reply), findsNothing);
    expect(find.byTooltip(en.moreActions), findsNothing);
    expect(find.byTooltip(en.forwardAction), findsOneWidget);
    await tester.tap(find.byTooltip(en.closeSelection));
    await settle(tester);
    expect(selecting(tester), isFalse);

    await press(tester, 'c1-m1');
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(selecting(tester), isFalse);
    expect(find.byType(ChatDetailScreen), findsOneWidget);
  });

  chatTest('an emoji on the bar reacts and ends selecting', three, (
    tester,
  ) async {
    await open(tester, 'c1');
    await press(tester, 'c1-m1');
    await tester.tap(find.byKey(const ValueKey('reaction-pick-👍')));
    await tester.pump();
    expect(selecting(tester), isFalse);
    expect(bar, findsNothing);
  });

  chatTest('outside selecting: tap, scroll, swipe to reply, right click', [
    for (var i = 1; i <= 9; i++) text(i.isEven ? me : sara, 'line\n' * 6),
  ], (tester) async {
    await open(tester, 'c1');
    await tap(tester, 'c1-m9');
    expect(selecting(tester), isFalse);
    // A drag that starts on a message scrolls.
    final before = tester.getTopLeft(body('c1-m8')).dy;
    await tester.drag(body('c1-m8'), const Offset(0, 120));
    await settle(tester);
    expect(tester.getTopLeft(body('c1-m8')).dy, greaterThan(before + 50));
    expect(selecting(tester), isFalse);
    await tester.drag(body('c1-m8'), const Offset(100, 0));
    await settle(tester);
    expect(find.byTooltip(en.cancelReply), findsOneWidget);
    expect(selecting(tester), isFalse);
    await tester.tap(body('c1-m8'), buttons: kSecondaryButton);
    await settle(tester);
    expect(find.byKey(const ValueKey('message-menu')), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await settle(tester);

    // Selecting: scrolling keeps what is selected, a swipe does not reply.
    await tester.tap(find.byTooltip(en.cancelReply));
    await settle(tester);
    await press(tester, 'c1-m8');
    await tester.drag(body('c1-m8'), const Offset(100, 0));
    await settle(tester);
    expect(find.byTooltip(en.cancelReply), findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -80));
    await settle(tester);
    expect(selected(tester), {'c1-m8'});
  });

  final kinds = [
    text(sara, 'hello **bold**'),
    file(sara, 'photo.jpg', 'image/jpeg'),
    file(me, 'report.pdf', 'application/pdf'),
    file(sara, 'voice_3000.m4a', 'audio/mp4'),
    file(me, 'clip.mp4', 'video/mp4'),
    file(me, 'sticker_1.webp', 'image/webp'),
  ];
  chatTest('every kind of message can be selected', kinds, (tester) async {
    tester.view.physicalSize = const Size(400, 1800);
    await open(tester, 'c1');
    for (var i = 1; i <= kinds.length; i++) {
      await press(tester, 'c1-m$i');
      expect(selected(tester), {'c1-m$i'}, reason: kinds[i - 1].text);
      await tap(tester, 'c1-m$i');
      expect(selecting(tester), isFalse);
    }
    await press(tester, 'c1-m1');
    for (var i = 2; i <= kinds.length; i++) {
      await tap(tester, 'c1-m$i');
    }
    expect(selected(tester), hasLength(kinds.length));
  });

  chatTest('photos shown as one album are selected together', [
    for (var i = 0; i < 4; i++) file(sara, 'p$i.jpg', 'image/jpeg'),
  ], (tester) async {
    tester.view.physicalSize = const Size(400, 2400);
    await open(tester, 'c1');
    expect(find.byType(ConversationMessageBubble), findsOneWidget);
    await press(tester, 'c1-m4');
    expect(find.text(en.selectedCount(4)), findsOneWidget);
    expect(find.byType(ConversationMessageBubble), findsNWidgets(4));
    await tap(tester, 'c1-m2');
    expect(selected(tester), {'c1-m1', 'c1-m3', 'c1-m4'});
  });

  chatTest('nothing stays selected in another chat', three, (tester) async {
    await open(tester, 'c1');
    await press(tester, 'c1-m2');
    // The same screen given another chat (the wide layout), then back.
    await open(tester, 'g1');
    expect(selecting(tester), isFalse);
    expect(selected(tester), isEmpty);
    expect(bar, findsNothing);
    await open(tester, 'c1');
    expect(selecting(tester), isFalse);
  });

  chatTest('Arabic, on a narrow phone, with large text', three, (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, 'c1', locale: const Locale('ar'));
    await press(tester, 'c1-m2');
    // Mine is on the left in Arabic: its mark is on the right.
    final mark = tester.getCenter(
      find.byKey(const ValueKey('message-selected')),
    );
    expect(mark.dx, greaterThan(tester.getRect(body('c1-m2')).right));
    final emojis = tester.getRect(bar);
    expect(emojis.left, greaterThanOrEqualTo(7.9));
    expect(emojis.right, lessThanOrEqualTo(312.1));
    // No room for Reply on the bar: it is in the menu.
    expect(find.byTooltip(ar.reply), findsNothing);
    await tester.tap(find.byTooltip(ar.moreActions));
    await settle(tester);
    expect(find.text(ar.reply), findsOneWidget);
    await tester.tap(find.text(ar.reply));
    await settle(tester);
    expect(find.byTooltip(ar.cancelReply), findsOneWidget);
    expect(selecting(tester), isFalse);
  });

  Finder label(String id) => find.descendant(
    of: bubble(id),
    matching: find.byKey(const ValueKey('forwarded-label')),
  );

  /// What was sent after the messages of [start], oldest first.
  Future<List<Map<String, Object?>>> sent(WidgetTester tester) async =>
      (await tester.runAsync(
        () => db.query('messages', where: 'seq_id IS NULL', orderBy: 'rowid'),
      ))!;

  for (final target in ['g1', 'c1']) {
    chatTest('forwarding several to ${target == 'c1' ? 'the same chat' : 'a '
        'group'}: order, content, sender and label', kinds, (tester) async {
      tester.view.physicalSize = const Size(400, 2600);
      await open(tester, 'c1');
      final original = await tester.runAsync(
        () => db.query('messages', where: 'seq_id IS NOT NULL'),
      );
      // Selected last to first: they still go in the order of the chat.
      await press(tester, 'c1-m${kinds.length}');
      for (var i = kinds.length - 1; i >= 1; i--) {
        await tap(tester, 'c1-m$i');
      }
      await tester.tap(find.byKey(const ValueKey('selection-forward')));
      await settle(tester, 30);
      await tester.tap(find.text(target == 'c1' ? 'Sara' : 'Team').last);
      await settle(tester);
      await tester.tap(find.bySemanticsLabel(en.send));
      await settle(tester, 60);

      final rows = await sent(tester);
      expect([for (final r in rows) r['text']], [for (final k in kinds) k.text]);
      expect([
        for (final r in rows) r['asset_id'],
      ], [for (final k in kinds) k.asset == null ? null : 'c1-${k.asset}']);
      for (final r in rows) {
        expect(r['sender_id'], me);
        expect(r['conversation_id'], target);
        expect(r['is_forwarded'], 1);
      }
      expect({for (final r in rows) r['local_id']}, hasLength(kinds.length));
      expect(
        await tester.runAsync(
          () => db.query('messages', where: 'seq_id IS NOT NULL'),
        ),
        original,
        reason: 'the originals are as they were',
      );

      // On the screen, and again after opening the chat anew.
      for (final key in ['again', null]) {
        if (key != null) {
          await open(tester, target, key: const ValueKey('again'));
        }
        for (final r in rows) {
          expect(label('${r['local_id']}'), findsOneWidget);
        }
        expect(label('$target-m1'), findsNothing);
      }
    });
  }

  chatTest('the label on what I sent and what I got, not on the others', [
    text(sara, 'theirs', forwarded: true),
    text(me, 'mine', forwarded: true),
    text(sara, 'written'),
    text(me, 'written too'),
    file(me, 'sticker_1.webp', 'image/webp', forwarded: true),
  ], (tester) async {
    for (final id in ['c1', 'g1']) {
      await open(tester, id, key: ValueKey(id));
      expect(label('$id-m1'), findsOneWidget);
      expect(label('$id-m2'), findsOneWidget);
      expect(label('$id-m3'), findsNothing);
      expect(label('$id-m4'), findsNothing);
      Color colour(String of) => tester
          .widget<Text>(
            find.descendant(of: label(of), matching: find.byType(Text)),
          )
          .style!
          .color!;
      // White only inside my bubble; a sticker has none.
      expect(colour('$id-m2').computeLuminance(), greaterThan(.9));
      expect(colour('$id-m5'), colour('$id-m1'));
    }
  });

  chatTest('a live forwarded message has the label', [text(sara, 'a')], (
    tester,
  ) async {
    await open(tester, 'c1');
    for (final (seq, forwarded) in [(2, true), (3, false)]) {
      service.live.add({
        'type': 'PUSH_MESSAGE',
        'message': {
          'sender_id': sara,
          'local_id': 'live-$seq',
          'conversation_id': 'c1',
          'text': 'live $seq',
          'seq_id': seq,
          'created_at': '2026-10-16T09:01:0${seq}Z',
          if (forwarded) 'is_forwarded': true,
        },
      });
      await settle(tester);
    }
    expect(label('live-2'), findsOneWidget);
    expect(bubble('live-3'), findsOneWidget);
    expect(label('live-3'), findsNothing);
  });

  chatTest('a forwarded message that failed and is sent again is still '
      'forwarded', [text(sara, 'a')], (tester) async {
    await tester.runAsync(
      () => db.insert('messages', {
        'local_id': 'failed',
        'conversation_id': 'c1',
        'sender_id': me,
        'text': 'passed on',
        'status': 'FAILED',
        'is_forwarded': 1,
        'created_at': '2026-10-16T09:02:00Z',
        'updated_at': '2026-10-16T09:02:00Z',
      }),
    );
    await open(tester, 'c1');
    expect(label('failed'), findsOneWidget);
    tester
        .widget<ConversationMessageBubble>(bubble('failed'))
        .onRetry();
    await settle(tester, 30);
    final row = (await sent(tester)).single;
    expect(row['status'], 'PENDING');
    expect(row['is_forwarded'], 1);
    expect(label('failed'), findsOneWidget);
  });

  chatTest('the flag is learnt again from the server', [text(me, 'old')], (
    tester,
  ) async {
    await tester.runAsync(
      () => MessagesDao().upsertOwnSyncedMessage(
        const MessageRow(
          localId: 'c1-m1',
          conversationId: 'c1',
          senderId: me,
          seqId: 1,
          text: 'old',
          status: 'SENT',
          isForwarded: true,
          createdAt: '2026-10-16T09:00:00Z',
          updatedAt: '2026-10-16T09:00:00Z',
        ),
      ),
    );
    await open(tester, 'c1');
    expect(label('c1-m1'), findsOneWidget);
  });
}
