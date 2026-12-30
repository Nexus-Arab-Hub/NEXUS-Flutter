import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/message_search.dart';
import 'package:nexus/local_storage/daos/messages_dao.dart';
import 'package:nexus/models/text_match.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/token_storage.dart';
import 'package:nexus/services/message_search_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'chat_history_paging_test.dart' show jwtFor, openSeededDb;

class _SearchService extends Fake implements ChatService {
  bool fail = false;

  @override
  Future<MessageSearch> localSearch() async {
    if (fail) throw StateError('Temporary read failure');
    return MessageSearch('me', (_) => false);
  }
}

Future<void> waitForResults(MessageSearchController controller) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (controller.loading && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(controller.loading, isFalse);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Database db;
  final search = MessageSearch('me', (_) => false);
  const dao = MessagesDao();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    db = await openSeededDb();
  });
  tearDown(() async => db.close());

  test(
    'failed next page retries the same cursor and logout clears all hits',
    () async {
      final service = _SearchService();
      final controller = MessageSearchController(service);
      addTearDown(controller.dispose);
      controller.change('number');
      await waitForResults(controller);
      expect(controller.hits.length, 30);
      expect(controller.hasMore, isTrue);
      service.fail = true;
      controller.more();
      await waitForResults(controller);
      expect(controller.failed, isTrue);
      expect(controller.hits.length, 30);
      service.fail = false;
      controller.retry();
      await waitForResults(controller);
      expect(
        controller.hits.map((h) => h.seqId),
        List.generate(60, (i) => 200 - i),
      );
      await TokenStorage().clearTokens();
      await Future<void>.delayed(Duration.zero);
      expect(controller.query, isEmpty);
      expect(controller.hits, isEmpty);
    },
  );

  test('scoped selection survives edits and moves after local hide', () async {
    final controller = MessageSearchController(_SearchService(), chat: 'c1');
    addTearDown(controller.dispose);
    controller.change('number');
    await waitForResults(controller);
    expect(controller.selected?.seqId, 200);
    controller.index = 98;
    Future<void> mutation(Future<void> Function() action) async {
      final end = DateTime.now().add(const Duration(seconds: 5));
      var done = false;
      void watch() {
        if (!controller.loading) done = true;
      }

      controller.addListener(watch);
      await action();
      while (!done && DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      controller.removeListener(watch);
      expect(done, isTrue);
    }

    await mutation(
      () => dao.applyEdit('c1', (seqId: 2, text: 'outside', assetId: null)),
    );
    expect(controller.selected?.seqId, 99);
    await mutation(() async {
      await dao.hideMessageForMe('c1', 99);
    });
    expect(controller.selected?.seqId, 100);
    controller.change('pending');
    controller.change('');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(controller.hits, isEmpty);
  });

  test('v11 upgrade is idempotent and preserves history', () async {
    await db.execute('DROP INDEX idx_messages_search_time');
    await db.execute('DROP INDEX idx_messages_search_chat_time');
    await AppDatabase.upgradeSchema(db, 11);
    await AppDatabase.upgradeSchema(db, 11);
    expect(
      (await search.search('number', conversationId: 'c1')).hits.length,
      200,
    );
  });

  test(
    'keyset pages cover equal timestamps once and find sparse tail hits',
    () async {
      expect((await search.search('number 1', limit: 1)).next, isNotNull);
      expect(
        (await search.search('number 2', limit: 20)).hits.last.localId,
        'm2',
      );
      await db.execute("UPDATE messages SET created_at='2026-01-01T00:00:00Z'");
      final ids = <String>[];
      SearchCursor? cursor;
      do {
        final page = await search.search(' NuMbEr ', limit: 10, after: cursor);
        ids.addAll(page.hits.map((m) => m.localId));
        cursor = page.next;
        if (cursor != null) {
          await expectLater(
            search.search('other', after: cursor),
            throwsArgumentError,
          );
        }
      } while (cursor != null && ids.length <= 200);
      expect(ids, (List.generate(200, (i) => 'm${i + 1}')..sort()).reversed);
      expect(cursor, isNull);
    },
  );

  test(
    'cross-chat literal matches, no file names, no foreign accounts',
    () async {
      await db.execute(
        "INSERT INTO conversations(id,type,created_at) VALUES('c2','GROUP','2026-01-01')",
      );
      await db.execute(
        "UPDATE messages SET conversation_id='c2', text=? WHERE seq_id=2",
        ['Mount %_** " أهلا 😀 Mount'],
      );
      await db.execute(
        "UPDATE messages SET text='Mount.pdf',asset_id='x' WHERE seq_id=3",
      );
      for (final q in ['ount', '%_**', 'أهلا', '😀', '"', 'M']) {
        final result = await search.search(q, conversationId: 'c2');
        expect(result.hits.single.localId, 'm2');
      }
      expect((await search.search('ount', conversationId: 'c1')).hits, isEmpty);
      final only = (await search.search('ount')).hits.single;
      expect(only.ranges.length, 2);
      expect((await search.search('   ')).hits, isEmpty);
      expect(
        await MessageSearch(
          'other',
          (_) => false,
        ).resolve((hit: only, query: 'ount')),
        isNull,
      );
      await expectLater(
        MessageSearch('other', (_) => false).search('ount'),
        throwsStateError,
      );
      await db.delete('conversations', where: 'id=?', whereArgs: ['c2']);
      expect(await search.resolve((hit: only, query: 'ount')), isNull);
    },
  );

  test(
    'SQL filtering agrees with Dart for literal and Unicode queries',
    () async {
      final bodies = [
        'Key',
        'İstanbul',
        'Kİ',
        'CAFÉ',
        'أهلاً 😀',
        'A%_b',
        'ΚΟΣ',
      ];
      await db.delete(
        'messages',
        where: 'seq_id IS NULL OR seq_id > ?',
        whereArgs: [bodies.length],
      );
      for (var i = 0; i < bodies.length; i++) {
        await db.update(
          'messages',
          {'text': bodies[i]},
          where: 'seq_id = ?',
          whereArgs: [i + 1],
        );
      }
      for (final query in [
        'key',
        'K',
        'i',
        'ki',
        'ix',
        'café',
        'أه',
        '😀',
        '%_',
        'κος',
      ]) {
        final expected = [
          for (var i = 0; i < bodies.length; i++)
            if (containsSearchMatch(bodies[i], query)) i + 1,
        ];
        for (final scope in [null, 'c1']) {
          final page = await search.search(query, conversationId: scope);
          expect(
            page.hits.map((hit) => hit.seqId),
            unorderedEquals(expected),
            reason: query,
          );
        }
      }
    },
  );

  test('Arabic names match across letter forms and vowel marks', () async {
    const names = [
      (body: 'وصل أَحْمَد مساءً', query: 'احمد', match: 'أَحْمَد'),
      (body: 'اتصلت بـ **إبراهيم** اليوم', query: 'ابراهيم', match: 'إبراهيم'),
      (body: 'حضرت فاطمة', query: 'فاطمه', match: 'فاطمة'),
    ];
    for (final (index, name) in names.indexed) {
      await db.update(
        'messages',
        {'text': name.body},
        where: 'seq_id = ?',
        whereArgs: [index + 1],
      );
    }

    for (final (index, name) in names.indexed) {
      final scoped = await search.search(name.query, conversationId: 'c1');
      expect(scoped.hits.single.seqId, index + 1, reason: name.query);
      final global = (await search.search(name.query)).hits.single;
      expect(global.seqId, index + 1, reason: name.query);
      final range = global.ranges.single;
      expect(global.snippet.substring(range.start, range.end), name.match);
    }
  });

  test('Arabic, Persian, and Western digits match the same numbers', () async {
    const numbers = ['١٢', '۱۲', '12', '1َ2', '٣٤'];
    await db.delete('messages', where: 'seq_id IS NULL OR seq_id > 5');
    for (final (index, number) in numbers.indexed) {
      await db.update(
        'messages',
        {'text': 'Ref $number'},
        where: 'seq_id = ?',
        whereArgs: [index + 1],
      );
    }

    for (final query in ['12', '١٢', '۱۲', 'ref 12']) {
      final scoped = await search.search(query, conversationId: 'c1');
      expect(scoped.hits.map((hit) => hit.seqId), [1, 2, 3, 4], reason: query);
      final global = await search.search(query);
      expect(
        global.hits.map((hit) => hit.seqId),
        unorderedEquals([1, 2, 3, 4]),
        reason: query,
      );
      for (final hit in global.hits) {
        final range = hit.ranges.single;
        final number = numbers[hit.seqId! - 1];
        expect(
          hit.snippet.substring(range.start, range.end),
          query.startsWith('ref') ? 'Ref $number' : number,
          reason: query,
        );
      }
    }
  });

  test(
    'search crosses hidden formatting markers and ignores the markers',
    () async {
      await db.update('messages', {
        'text': 'Team **meeting** notes',
      }, where: 'seq_id = 1');
      for (final chat in [null, 'c1']) {
        final page = await search.search('team meeting', conversationId: chat);
        expect(page.hits.single.localId, 'm1');
        if (chat == null) {
          expect(page.hits.single.snippet, 'Team meeting notes');
        }
        expect((await search.search('**', conversationId: chat)).hits, isEmpty);
      }
    },
  );

  test('edits, local hides and tombstones invalidate targets', () async {
    final hit = (await search.search('number 200')).hits.single;
    final target = (hit: hit, query: 'number 200');
    await dao.applyEdit('c1', (seqId: 200, text: 'changed', assetId: null));
    expect(await search.resolve(target), isNull);
    await dao.hideMessageForMe('c1', 200);
    expect((await search.search('changed')).hits, isEmpty);
    expect(await search.window('c1', 'm200', before: 2, after: 2), isNull);
    await dao.deleteMessagesBySeqIds('c1', [199]);
    expect((await search.search('number 199')).hits, isEmpty);
  });

  test(
    'bounded windows in both directions skip hidden gaps and include pending',
    () async {
      for (var i = 95; i < 100; i++) {
        await dao.hideMessageForMe('c1', i);
      }
      final page = (await search.window('c1', 'm100', before: 2, after: 2))!;
      expect(page.rows.map((r) => r.seqId), [93, 94, 100, 101, 102]);
      expect(page.newer && page.older, isTrue);
      final bottom = (await search.window('c1', 'm199', before: 0, after: 2))!;
      expect(bottom.rows.last.localId, 'pending-1');
      expect(bottom.newer, isFalse);
      final pending = (await search.window(
        'c1',
        'pending-1',
        before: 2,
        after: 2,
      ))!;
      expect(pending.rows.map((r) => r.seqId), [199, 200, null]);
      final hit = (await search.search('sent yet')).hits.single;
      await dao.markMessageSent(hit.localId, 201);
      expect((await search.resolve((hit: hit, query: 'sent yet')))?.seqId, 201);
    },
  );

  test('cropping keeps graphemes and original match offsets', () {
    final text = '${'👨‍👩‍👦' * 15}İ أهلا Mount mount ${'🙂' * 60}';
    final s = searchSnippet(text, findSearchMatches(text, 'ount'));
    expect(s.text.startsWith('…👨‍👩‍👦'), isTrue);
    expect(s.text.endsWith('🙂…'), isTrue);
    expect(s.ranges.map((r) => s.text.substring(r.start, r.end)), [
      'ount',
      'ount',
    ]);
  });
}
