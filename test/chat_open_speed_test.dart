import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/messages_dao.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_recent_messages.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Counts the reads; comes with sqflite_common_ffi.
// ignore: depend_on_referenced_packages
import 'package:sqflite_common/sqflite_logger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

class _Offline implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => false;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

/// How a chat opens: from the phone's own copy, with few reads the first
/// time, and at once when it was open before.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;
  late ChatService service;
  final reads = <String>[];

  Future<void> start({int texts = 3, int photos = 0}) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    // ignore: experimental_member_use
    final factory = SqfliteDatabaseFactoryLogger(
      databaseFactoryFfi,
      options: SqfliteLoggerOptions(
        type: SqfliteDatabaseFactoryLoggerType.all,
        log: (event) {
          if (event is SqfliteLoggerSqlEvent) reads.add(event.sql);
        },
      ),
    );
    db = await factory.openDatabase(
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
      'title': 'Class',
      'created_at': '2026-10-16T09:00:00Z',
    });
    for (var seq = 1; seq <= texts + photos; seq++) {
      final photo = seq <= photos;
      if (photo) {
        await db.insert('asset_cache', {
          'asset_id': 'a$seq',
          'file_name': 'photo$seq.jpg',
          'mime_type': 'image/jpeg',
          'size_bytes': 1000,
          'download_state': 'NOT_DOWNLOADED',
          'fetched_at': '2026-10-16T09:00:00Z',
        });
      }
      await db.insert('messages', {
        'local_id': 'm$seq',
        'conversation_id': 'c1',
        'sender_id': 'sara',
        'seq_id': seq,
        'text': photo ? '' : 'message $seq',
        if (photo) 'asset_id': 'a$seq',
        'status': 'DELIVERED',
        'created_at': '2026-10-16T09:00:${'$seq'.padLeft(2, '0')}Z',
        'updated_at': '2026-10-16T09:00:${'$seq'.padLeft(2, '0')}Z',
      });
    }
    final client = MockClient((_) => Completer<http.Response>().future);
    service = ChatService(
      client: client,
      workspace: WorkspaceService(client: client),
      authSession: AuthSession(() async {}),
      connectivityFactory: () => _Offline(),
      webSocketConnector: (url, headers) =>
          Future<WebSocket>.error(const SocketException('offline')),
    );
  }

  Widget chat({int unread = 0}) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: ChatDetailScreen(
      service: service,
      chat: ChatConversation(
        id: 'c1',
        name: 'Class',
        avatarUrl: '',
        lastMessage: '',
        timestamp: DateTime(2026, 10, 16),
        unreadCount: unread,
        isOnline: false,
        type: ChatType.group,
      ),
    ),
  );

  Future<void> settle(WidgetTester tester, [int steps = 15]) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Iterable<String> shown(WidgetTester tester) => tester
      .widgetList<ConversationMessageBubble>(
        find.byType(ConversationMessageBubble),
      )
      .map((b) => b.message.localId);

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 4);
  }

  void screenTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final plugin in [
        'xyz.luan/audioplayers',
        'xyz.luan/audioplayers.global',
        'com.llfbandit.record/messages',
        'dexterous.com/flutter/local_notifications',
      ]) {
        messenger.setMockMethodCallHandler(
          MethodChannel(plugin),
          (_) async => null,
        );
      }
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exception is MissingPluginException) return;
        original?.call(details);
      };
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          await service.dispose();
          await db.close();
        });
        await tester.pump(const Duration(minutes: 2));
        FlutterError.onError = original;
        ChatService.clearAllCachedIdentities();
      }
    });
  }

  screenTest('a chat full of photos opens with few reads', (tester) async {
    await tester.runAsync(() => start(texts: 2, photos: 48));
    reads.clear();
    await tester.pumpWidget(chat());
    for (var i = 0; i < 300 && shown(tester).isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump();
    }
    expect(shown(tester), isNotEmpty);
    final assets = reads.where((sql) => sql.contains('asset_cache')).length;
    debugPrint('READS before the first message: ${reads.length}, '
        'of attachments: $assets');
    expect(assets, lessThanOrEqualTo(4));
  });

  Future<void> store(int seq, {String? text}) => db.insert('messages', {
    'local_id': 'm$seq',
    'conversation_id': 'c1',
    'sender_id': 'sara',
    'seq_id': seq,
    'text': text ?? 'message $seq',
    'status': 'DELIVERED',
    'created_at': DateTime.utc(2026, 10, 16, 10, 0, seq).toIso8601String(),
    'updated_at': DateTime.utc(2026, 10, 16, 10, 0, seq).toIso8601String(),
  });

  screenTest('opened again: its messages are in the first frame', (
    tester,
  ) async {
    await tester.runAsync(start);
    await tester.pumpWidget(chat());
    expect(shown(tester), isEmpty, reason: 'the first time, read from disk');
    await settle(tester);
    expect(shown(tester).toSet(), {'m1', 'm2', 'm3'});
    await leave(tester);

    await tester.pumpWidget(chat());
    expect(shown(tester).toSet(), {'m1', 'm2', 'm3'});
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await settle(tester);
    expect(shown(tester).toSet(), {'m1', 'm2', 'm3'});
  });

  screenTest('what changed meanwhile shows, with no gap in between', (
    tester,
  ) async {
    await tester.runAsync(start);
    await tester.pumpWidget(chat());
    await settle(tester);
    await leave(tester);
    await tester.runAsync(() async {
      for (var seq = 4; seq <= 70; seq++) {
        await store(seq);
      }
    });

    await tester.pumpWidget(chat());
    expect(shown(tester), contains('m3'));
    await settle(tester);
    expect(shown(tester), contains('m70'));
    // Scrolled to the very top, every message was on the way.
    final seen = <String>{...shown(tester)};
    final list = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .firstWhere((s) => s.position.maxScrollExtent > 500);
    for (var i = 0; i < 60 && !seen.contains('m1'); i++) {
      list.position.jumpTo(
        (list.position.pixels + 300).clamp(0, list.position.maxScrollExtent),
      );
      await settle(tester, 2);
      seen.addAll(shown(tester));
    }
    expect(seen, {for (var seq = 1; seq <= 70; seq++) 'm$seq'});
  });

  screenTest('a message deleted or hidden meanwhile never shows again', (
    tester,
  ) async {
    await tester.runAsync(start);
    for (final change in [
      () => const MessagesDao().deleteMessagesBySeqIds('c1', [2]),
      () async => const MessagesDao().hideMessageForMe('c1', 3),
    ]) {
      await tester.pumpWidget(chat());
      await settle(tester);
      await leave(tester);
      await tester.runAsync(change);
      await tester.pumpWidget(chat());
      expect(shown(tester), isEmpty, reason: 'read from the phone instead');
      await settle(tester);
      await leave(tester);
    }
    await tester.pumpWidget(chat());
    expect(shown(tester), contains('m1'));
    expect(shown(tester), isNot(contains('m3')));
    expect(find.textContaining('message 2', findRichText: true), findsNothing);
  });

  screenTest('signing out forgets, also for a chat still open', (
    tester,
  ) async {
    await tester.runAsync(start);
    await tester.pumpWidget(chat());
    await settle(tester);
    ChatService.clearAllCachedIdentities();
    await leave(tester); // kept nothing on its way out
    expect(ChatRecentMessages.get('me', 'c1'), isNull);
    await tester.pumpWidget(chat());
    expect(shown(tester), isEmpty);
    await settle(tester);
  });

  screenTest('with unread messages it opens as before, not from memory', (
    tester,
  ) async {
    await tester.runAsync(start);
    await tester.pumpWidget(chat());
    await settle(tester);
    await leave(tester);
    await tester.pumpWidget(chat(unread: 2));
    expect(shown(tester), isEmpty);
    await settle(tester);
    expect(shown(tester), contains('m3'));
  });

  screenTest('scrolling up at once: nothing moves when the phone answers, '
      'and older messages still load', (tester) async {
    await tester.runAsync(() async {
      await start();
      for (var seq = 4; seq <= 70; seq++) {
        await store(seq);
      }
    });
    await tester.pumpWidget(chat());
    await settle(tester);
    await leave(tester);

    await tester.pumpWidget(chat());
    ScrollPosition position() => tester
        .stateList<ScrollableState>(
          find.descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          ),
        )
        .first
        .position;
    position().jumpTo(700);
    await tester.pump();
    final area = tester.getRect(find.byType(CustomScrollView));
    Finder bubble(String id) => find.byWidgetPredicate(
      (w) => w is ConversationMessageBubble && w.message.localId == id,
    );
    final probe = shown(tester).firstWhere((id) {
      final box = tester.getRect(bubble(id));
      return box.top > area.top + 150 && box.bottom < area.bottom - 200;
    });
    final before = tester.getTopLeft(bubble(probe)).dy;
    await settle(tester);
    expect(tester.getTopLeft(bubble(probe)).dy, closeTo(before, 1));

    // Dragged to the top of what is loaded: the rest comes.
    for (var i = 0; i < 40 && !shown(tester).contains('m1'); i++) {
      position().jumpTo(
        (position().pixels + 400).clamp(0, position().maxScrollExtent),
      );
      await settle(tester, 2);
    }
    expect(shown(tester), contains('m1'));
  });

  screenTest('only the latest page of a chat is kept', (tester) async {
    await tester.runAsync(() async {
      await start();
      for (var seq = 4; seq <= 70; seq++) {
        await store(seq);
      }
    });
    await tester.pumpWidget(chat());
    await settle(tester);
    await leave(tester);
    final kept = ChatRecentMessages.get('me', 'c1')!;
    expect(kept.messages.length, 50);
    expect(kept.floorSeqId, 21);
    expect(kept.hasOlder, isTrue);
  });
}
