// Run with flutter test --no-pub test/message_search_benchmark.dart
import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/daos/message_search.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/message_search_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'chat_history_paging_test.dart' show jwtFor, openSeededDb;

class _LocalService extends Fake implements ChatService {
  final scan = Stopwatch();
  @override
  Future<MessageSearch> localSearch() async {
    scan
      ..reset()
      ..start();
    return MessageSearch('me', (_) => false);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  test('median input-to-results latency for 10,000 messages', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    final db = await openSeededDb();
    addTearDown(db.close);
    await db.delete('messages');
    await db.execute("""
      WITH RECURSIVE ids(n) AS (
        VALUES(1) UNION ALL SELECT n+1 FROM ids WHERE n<10000
      )
      INSERT INTO messages(local_id,conversation_id,sender_id,seq_id,text,status,created_at,updated_at)
      SELECT 'm'||n,'c1','me',n,
        'Team meeting meeting notes اجتماع الفريق '||n||
        CASE WHEN n%1000=0 THEN ' Deadline موعد' ELSE '' END,
        'DELIVERED',datetime('2026-01-01','+'||n||' seconds'),'2026-01-01'
      FROM ids
    """);
    for (final chat in [null, 'c1']) {
      final service = _LocalService();
      final controller = MessageSearchController(service, chat: chat);
      addTearDown(controller.dispose);
      for (final query in ['meeting', 'deadline', 'موعد', 'absent']) {
        final samples = <int>[];
        final scans = <int>[];
        for (var i = 0; i < 6; i++) {
          final done = Completer<void>();
          void listen() {
            if (!controller.loading) done.complete();
          }

          controller.addListener(listen);
          final watch = Stopwatch()..start();
          controller.change(query);
          await done.future;
          if (i > 0) {
            samples.add(watch.elapsedMicroseconds);
            scans.add(service.scan.elapsedMicroseconds);
          }
          controller.removeListener(listen);
          expect(controller.failed, isFalse);
          expect(controller.hits.length, switch (query) {
            'meeting' => chat == null ? 30 : 10000,
            'absent' => 0,
            _ => 10,
          });
        }
        samples.sort();
        scans.sort();
        // ignore: avoid_print
        print(
          '${chat ?? "global"} $query ${samples[2] / 1000} ms (after debounce: ${scans[2] / 1000} ms)',
        );
      }
    }
  });
}
