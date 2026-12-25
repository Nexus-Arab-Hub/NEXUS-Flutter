import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/services/background_delivery.dart';
import 'package:nexus/services/message_preview_preference.dart';
import 'package:nexus/services/notification_service.dart';
import 'package:nexus/services/push_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The phone's notification list: one entry per (tag, id), as on Android.
class Tray extends Fake implements FlutterLocalNotificationsPlugin {
  final shown = <(String?, int),
      ({String? title, String? body, String? payload,
          AndroidNotificationDetails android})>{};

  /// What a tap opens: Android keeps one target per id, whatever the tag.
  final opens = <int, String?>{};

  Iterable<String?> get chats => shown.keys.map((key) => opens[key.$2]);

  /// What Android posts for a push, once NexusMessagingService.kt named it.
  void systemPush(String chat) => shown[('chat:$chat', 0)] = (
    title: 'New message',
    body: 'You have a new message',
    payload: null,
    android: AndroidNotificationDetails('c', 'c', tag: 'chat:$chat'),
  );

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    final android = notificationDetails!.android!;
    opens[id] = payload;
    shown[(android.tag, id)] =
        (title: title, body: body, payload: payload, android: android);
  }

  @override
  Future<void> cancel(int id, {String? tag}) async => shown.remove((tag, id));

  @override
  Future<void> cancelAll() async => shown.clear();
}

/// Pushes that arrive while the app is closed: one notification per person
/// or group, not one per message.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;
  late Tray tray;

  Future<void> chat(String id, String type, String? title) async {
    await db.insert('conversations', {
      'id': id,
      'type': type,
      'title': title,
      'created_at': '2026-12-24T08:00:00Z',
    });
    for (final user in ['me', 'sara', if (type.contains('GROUP')) 'omar']) {
      await db.insert('conversation_members', {
        'conversation_id': id,
        'user_id': user,
        'role': 'MEMBER',
        'joined_at': '2026-12-24T08:00:00Z',
      });
    }
  }

  Future<void> message(
    String chat,
    int seq,
    String text, {
    String from = 'sara',
    String status = 'DELIVERED',
  }) => db.insert('messages', {
    'local_id': '$chat-$seq',
    'conversation_id': chat,
    'sender_id': from,
    'seq_id': seq,
    'text': text,
    'status': status,
    'created_at': '2026-12-24T09:00:${'$seq'.padLeft(2, '0')}Z',
    'updated_at': '2026-12-24T09:00:00Z',
  });

  Future<void> push(
    String chat,
    int seq, {
    BackgroundDeliveryOutcome outcome = BackgroundDeliveryOutcome.delivered,
  }) {
    tray.systemPush(chat);
    return showGroupedPush({
      'type': 'chat.message',
      'conversation_id': chat,
      'message_seq_id': '$seq',
    }, outcome);
  }

  MessagingStyleInformation style(String chat) => tray.shown.values
      .singleWhere((n) => n.payload == chat)
      .android
      .styleInformation! as MessagingStyleInformation;

  setUp(() async {
    String part(Map<String, Object> m) =>
        base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
    SharedPreferences.setMockInitialValues({'app_locale': 'ar'});
    FlutterSecureStorage.setMockInitialValues({
      'access_token':
          '${part({'alg': 'none'})}.${part({'sub': 'me', 'exp': 4102444800})}.s',
    });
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
    for (final (id, name) in [('sara', 'Sara'), ('omar', 'Omar')]) {
      await db.insert('users', {
        'id': id,
        'display_name': name,
        'fetched_at': '2026-12-24T08:00:00Z',
      });
    }
    // As stored by the app: a two-person chat carries the person's name.
    await chat('d1', 'CONVERSATION_TYPE_DIRECT', 'Sara');
    await chat('g1', 'CONVERSATION_TYPE_GROUP', 'Mobile Dev');
    tray = Tray();
    NotificationService.setInstanceForTesting(
      NotificationService.custom(plugin: tray),
    );
  });

  tearDown(() async {
    AppLocaleController.locale.value = null;
    await db.close();
  });

  test('three messages from one person: one notification, with all three',
      () async {
    for (final (i, text) in ['hi', 'note: today', 'ok'].indexed) {
      await message('d1', i + 1, text);
      await push('d1', i + 1);
    }
    expect(tray.chats, ['d1'], reason: 'a tap opens the chat');
    final one = tray.shown.values.single;
    expect(one.title, 'Sara');
    expect(one.body, '3 رسائل جديدة');
    expect(one.android.silent, isTrue, reason: "Android's own already rang");
    expect(style('d1').messages!.map((m) => m.text), ['hi', 'note: today', 'ok']);
    expect(style('d1').messages!.map((m) => m.person!.name).toSet(), {'Sara'});
    expect(style('d1').groupConversation, isFalse);
  });

  test('a group has one notification naming each sender; another chat has '
      'its own', () async {
    await message('g1', 1, 'hello');
    await push('g1', 1);
    await message('g1', 2, 'done', from: 'omar');
    await push('g1', 2);
    await message('d1', 1, 'hi');
    await push('d1', 1);

    expect(tray.chats, unorderedEquals(['g1', 'd1']));
    expect(
      tray.shown.values.map((n) => n.title),
      unorderedEquals(['Mobile Dev', 'Sara']),
    );
    expect(style('g1').conversationTitle, 'Mobile Dev');
    expect(
      style('g1').messages!.map((m) => '${m.person!.name}: ${m.text}'),
      ['Sara: hello', 'Omar: done'],
    );
  });

  test('opening the chat also removes a push the app never handled',
      () async {
    tray.systemPush('d1');
    await NotificationService.instance.cancelNotification('d1');
    expect(tray.shown, isEmpty);
  });

  test('my own, read, deleted and hidden messages are left out', () async {
    await db.update(
      'conversation_members',
      {'last_read_seq_id': 1},
      where: 'user_id = ?',
      whereArgs: ['me'],
    );
    await message('d1', 1, 'read');
    await message('d1', 2, 'mine', from: 'me');
    await message('d1', 3, 'gone', status: 'DELETED');
    await message('d1', 4, 'new');
    await push('d1', 4);
    expect(style('d1').messages!.map((m) => m.text), ['new']);
    expect(tray.shown.values.single.body, 'new');
  });

  test('read before the push was handled: the notification goes', () async {
    await message('d1', 1, 'hi');
    await push('d1', 1);
    await db.update('conversation_members', {'last_read_seq_id': 1});
    await push('d1', 1);
    expect(tray.shown, isEmpty);
  });

  test('no connection: still one notification with the name, and the '
      'missing message is counted', () async {
    await message('d1', 1, 'hi');
    await push('d1', 1);
    await push('d1', 2, outcome: BackgroundDeliveryOutcome.notDelivered);
    final one = tray.shown.values.single;
    expect(one.title, 'Sara');
    expect(one.body, 'رسالتان جديدتان');
    expect(style('d1').messages!.map((m) => m.text), ['hi', 'رسالة جديدة']);
  });

  test('a photo is named in the app\'s language', () async {
    await message('g1', 1, 'IMG_20261225.jpg');
    await push('g1', 1);
    expect(style('g1').messages!.single.text, '📷 صورة');
  });

  test('previews turned off: who wrote, but not what', () async {
    await MessagePreviewPreference.save('me', false);
    await message('d1', 1, 'secret');
    await push('d1', 1);
    expect(tray.shown.values.single.title, 'Sara');
    expect(tray.shown.values.single.body, 'رسالة جديدة');
  });

  test('opening the chat removes its notification only', () async {
    await message('d1', 1, 'hi');
    await push('d1', 1);
    await message('g1', 1, 'hello');
    await push('g1', 1);
    await NotificationService.instance.cancelNotification('d1');
    expect(tray.chats, ['g1']);
  });

  test('signed out: nothing is added', () async {
    await message('d1', 1, 'hi');
    await push('d1', 1, outcome: BackgroundDeliveryOutcome.signedOut);
    expect(tray.shown.keys, [('chat:d1', 0)], reason: "only Android's own");
  });

  test('the Android side uses the same tag', () {
    expect(defaultTargetPlatform, TargetPlatform.android);
    expect(NotificationService.conversationTag(' d1 '), 'chat:d1');
  });
}
