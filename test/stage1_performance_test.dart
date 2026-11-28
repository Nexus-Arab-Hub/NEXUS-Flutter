import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/local_storage/daos/messages_dao.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/utils/bounded_concurrency.dart';
import 'package:nexus/widgets/nexus_ui/nexus_backdrop.dart';
import 'package:nexus/widgets/nexus_ui/nexus_controls.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('idle frames', () {
    /// Frames the widget asks for over [span] of idle time, letting time
    /// pass without drawing so only real requests are counted.
    Future<int> framesRequested(
      WidgetTester tester,
      Widget child, {
      Duration span = const Duration(seconds: 2),
    }) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
      await tester.pump(const Duration(seconds: 2)); // entry animations
      const tick = Duration(microseconds: 16667);
      var frames = 0;
      for (var t = Duration.zero; t < span; t += tick) {
        await tester.binding.delayed(tick);
        if (tester.binding.hasScheduledFrame) {
          frames++;
          await tester.pump();
        }
      }
      return frames;
    }

    testWidgets('the backdrop is drawn once and asks for no frames while '
        'idle', (tester) async {
      // It used to drift (10 updates a second); with Impeller each update
      // re-rendered the whole screen. Now it is still.
      final frames =
          await framesRequested(tester, const NexusBackdrop(child: SizedBox()));
      expect(frames, 0, reason: '$frames in 2 s');
    });

    testWidgets('the backdrop requests no frames while the app is in the '
        'background',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: NexusBackdrop(child: SizedBox())),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      // Draw whatever was already requested before pausing.
      await tester.pump();
      var requested = 0;
      for (var i = 0; i < 60; i++) {
        await tester.binding.delayed(const Duration(milliseconds: 50));
        if (tester.binding.hasScheduledFrame) requested++;
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(requested, 0);
    });

    testWidgets('soft and disabled buttons ask for no frames; a primary '
        'button only plays its one sheen sweep', (tester) async {
      final soft = await framesRequested(
        tester,
        NexusButton(
          label: 'Cancel',
          tone: NexusButtonTone.soft,
          onPressed: () {},
        ),
      );
      final disabled = await framesRequested(
        tester,
        const NexusButton(label: 'Add', onPressed: null),
      );
      final primary = await framesRequested(
        tester,
        NexusButton(label: 'Add', onPressed: () {}),
      );
      expect(soft, 0);
      expect(disabled, 0);
      // C2: the 2.8 s breathing glow looped forever (>100 frames in this
      // window); what is left is the single sheen sweep that ends ~3 s in.
      expect(primary, lessThan(80), reason: 'no endless glow ($primary)');
    });
  });

  group('getLatestMessageForConversation', () {
    late Database db;

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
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
    });
    tearDown(() async => db.close());

    Future<void> conversation(String id) => db.insert('conversations', {
          'id': id,
          'type': 'DIRECT',
          'title': id,
          'created_at': '2026-10-16T09:00:00Z',
        });

    Future<void> message(
      String conv,
      String localId, {
      int? seq,
      String createdAt = '2026-10-16T09:00:00Z',
      String status = 'DELIVERED',
    }) =>
        db.insert('messages', {
          'local_id': localId,
          'conversation_id': conv,
          'sender_id': 'me',
          'seq_id': seq,
          'text': localId,
          'status': status,
          'created_at': createdAt,
          'updated_at': createdAt,
        });

    test('returns what the full query returns, for every case', () async {
      // only sequenced
      await conversation('a');
      for (var s = 1; s <= 30; s++) {
        await message('a', 'a$s', seq: s);
      }
      // newest one hidden ("Delete for me")
      await conversation('b');
      for (var s = 1; s <= 5; s++) {
        await message('b', 'b$s', seq: s);
      }
      await db.insert('locally_deleted_messages', {
        'conversation_id': 'b',
        'seq_id': 5,
        'deleted_at': '2026-10-16T09:00:00Z',
      });
      // pending sends after sequenced ones, including a created_at tie
      await conversation('c');
      await message('c', 'c1', seq: 1);
      await message('c', 'c-p1',
          createdAt: '2026-10-16T10:00:00Z', status: 'PENDING');
      await message('c', 'c-p2',
          createdAt: '2026-10-16T10:00:00Z', status: 'PENDING');
      await message('c', 'c-p0',
          createdAt: '2026-10-16T09:30:00Z', status: 'PENDING');
      // empty
      await conversation('d');

      const dao = MessagesDao();
      final all = await dao.getLatestMessagesForConversations(
        ['a', 'b', 'c', 'd'],
      );
      for (final id in ['a', 'b', 'c', 'd']) {
        final one = await dao.getLatestMessageForConversation(id);
        expect(one?.localId, all[id]?.localId, reason: id);
      }
      expect(all['b']!.localId, 'b4');
    });
  });

  group('mapWithConcurrency', () {
    test('keeps order and never runs more than the limit at once', () async {
      var running = 0;
      var peak = 0;
      final results = await mapWithConcurrency(
        List.generate(25, (i) => i),
        (int i) async {
          running++;
          peak = running > peak ? running : peak;
          await Future<void>.delayed(Duration(milliseconds: 1 + (i % 3)));
          running--;
          return i * 2;
        },
        limit: 4,
      );
      expect(results, List.generate(25, (i) => i * 2));
      expect(peak, 4);
    });

    test('runs every item, then rethrows the first error', () async {
      final seen = <int>[];
      await expectLater(
        mapWithConcurrency([1, 2, 3, 4, 5], (int i) async {
          seen.add(i);
          if (i == 2) throw StateError('boom');
          return i;
        }),
        throwsA(isA<StateError>()),
      );
      expect(seen..sort(), [1, 2, 3, 4, 5]);
    });
  });

  test('Home starts the profile and workspace requests together', () async {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    // The profile is cached in SQLite after it loads.
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        singleInstance: false,
        onConfigure: AppDatabase.configureConnection,
        onCreate: (db, v) => AppDatabase.createSchema(db),
      ),
    );
    AppDatabase.instance.attachDatabaseForTesting(db, 'me');
    addTearDown(db.close);
    final started = <String>[];
    final release = Completer<void>();
    final client = MockClient((request) async {
      started.add(request.url.path);
      await release.future;
      return http.Response(jsonEncode({'workspaces': []}), 200);
    });
    final service = ApiHomeService(
      userService: UserService(client: client),
      workspaceService: WorkspaceService(client: client),
    );

    final data = service.fetchHomeData();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final inFlight = List<String>.from(started);
    release.complete();
    await data;

    expect(inFlight, hasLength(2), reason: '$inFlight');
    expect(inFlight.any((p) => p.contains('workspaces')), isTrue);
  });
}
