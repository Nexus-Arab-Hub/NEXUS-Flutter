import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/screens/conversation_management.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_draft_store.dart';
import 'package:nexus/services/chat_list_marks.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/voice_draft_store.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/utils/text_direction.dart';
import 'package:nexus/widgets/chat_theme.dart';
import 'package:nexus/widgets/conversation_composer.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'attachment_outbox_test.dart' show FakeBackend, jwtFor;
import 'chat_everyday_fixes_test.dart' show Network, ServerSocket;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late ChatService chat;
  late ServerSocket socket;
  late List<Map<String, dynamic>> frames;
  late List<String> recorderCalls;
  late List<String> playerCalls;
  MockStreamHandlerEventSink? playerEvents;
  late Directory files;
  var callActive = false;
  final navigator = GlobalKey<NavigatorState>();

  Future<void> settle(WidgetTester tester, [int steps = 25]) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  void openChat() {
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => ChatDetailScreen(
          service: chat,
          chat: ChatConversation(
            id: 'c1',
            name: 'Class',
            avatarUrl: '',
            lastMessage: '',
            timestamp: DateTime(2026, 10, 16),
            unreadCount: 0,
            isOnline: false,
            type: ChatType.group,
          ),
        ),
      ),
    );
  }

  /// Real file work takes a varying number of turns: waits for [done].
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 40 && !done(); i++) {
      await settle(tester, 4);
    }
    expect(done(), isTrue);
    await settle(tester, 6);
  }

  /// The chat "c1" opened from a list page, with [failed] unsent messages.
  Future<void> open(
    WidgetTester tester, {
    int failed = 0,
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    recorderCalls = [];
    playerCalls = [];
    callActive = false;
    files = Directory.systemTemp.createTempSync('voice_test');
    addTearDown(() => files.deleteSync(recursive: true));
    String? recordingTo;
    playerEvents = null;
    // Also the language of messages built without a context.
    AppLocaleController.locale.value = locale;
    addTearDown(() => AppLocaleController.locale.value = null);
    for (final name in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
      'dexterous.com/flutter/local_notifications',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        playerCalls.add(call.method);
        final id = call.arguments is Map
            ? (call.arguments as Map)['playerId']
            : null;
        if (call.method == 'create') {
          messenger.setMockStreamHandler(
            EventChannel('xyz.luan/audioplayers/events/$id'),
            MockStreamHandler.inline(
              onListen: (_, events) {
                playerEvents = events;
              },
            ),
          );
        } else if (call.method == 'setSourceUrl') {
          playerEvents?.success({'event': 'audio.onPrepared', 'value': true});
        }
        return null;
      });
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.record/messages'),
      (call) async {
        recorderCalls.add(call.method);
        final path = recordingTo;
        if (call.method == 'start') {
          recordingTo = (call.arguments as Map)['path'] as String;
          File('test/fixtures/voice_2s.m4a').copySync(recordingTo!);
        } else if (call.method == 'stop') {
          recordingTo = null;
          return path;
        } else if (call.method == 'cancel' && path != null) {
          File(path).deleteSync();
          recordingTo = null;
        }
        return null;
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('nexus/phone'),
      (_) async => callActive,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async => {for (final p in call.arguments as List) p: 1},
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => files.path,
    );
    SharedPreferences.setMockInitialValues({});
    ChatDraftStore.clearMemory();
    VoiceDraftStore.clearMemory();
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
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
      AppDatabase.instance.attachDatabaseForTesting(db, 'me');
      for (final id in ['c1', 'c2']) {
        await db.insert('conversations', {
          'id': id,
          'type': 'GROUP',
          'title': id,
          'created_at': '2026-10-16T09:00:00Z',
        });
        for (final user in ['me', 'sara']) {
          await db.insert('conversation_members', {
            'conversation_id': id,
            'user_id': user,
            'role': 'MEMBER',
            'joined_at': '2026-10-16T09:00:00Z',
          });
        }
      }
      for (var i = 0; i < failed; i++) {
        final at = DateTime.now()
            .toUtc()
            .subtract(Duration(minutes: 10 - i))
            .toIso8601String();
        await db.insert('messages', {
          'local_id': 'f$i',
          'conversation_id': 'c1',
          'sender_id': 'me',
          'text': 'unsent $i',
          'status': 'FAILED',
          'created_at': at,
          'updated_at': at,
        });
      }
      frames = [];
      final backend = FakeBackend();
      chat = ChatService(
        client: backend.client,
        workspace: WorkspaceService(client: backend.client),
        authSession: AuthSession(() async {}),
        connectivityFactory: () => Network(true),
        webSocketConnector: (_, _) async => socket = ServerSocket(frames),
      );
    });
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(340, 700) * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: Text('THE LIST')),
      ),
    );
    openChat();
    await settle(tester);
  }

  /// Runs [body] with the noise of missing plugins filtered out.
  void chatTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exception is! MissingPluginException) {
          original?.call(details);
        }
      };
      try {
        await body(tester);
        await tester.pumpWidget(const SizedBox());
        await settle(tester, 12); // let pending writes finish first
        await tester.runAsync(() async {
          await chat.dispose();
          await db.close();
        });
        await settle(tester, 4);
      } finally {
        FlutterError.onError = original;
      }
    });
  }

  Future<void> seed(String text) => db.insert('messages', {
    'local_id': 's1',
    'conversation_id': 'c1',
    'sender_id': 'me',
    'seq_id': 1,
    'text': text,
    'status': 'SENT',
    'created_at': DateTime.now().toUtc().toIso8601String(),
    'updated_at': DateTime.now().toUtc().toIso8601String(),
  });

  /// Reopens the chat with one sent message, on a phone [width] wide.
  Future<void> openWithMessage(
    WidgetTester tester,
    double width, {
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) async {
    await open(tester, locale: locale, textScale: textScale);
    navigator.currentState!.pop();
    await settle(tester, 8);
    tester.view.physicalSize = Size(width, 740) * 2;
    await tester.runAsync(() => seed('needle one'));
    openChat();
    await settle(tester);
  }

  final screen = find.byType(ChatDetailScreen);
  void deleted(String id) =>
      socket.receive({'type': 'CONVERSATION_DELETED', 'conversation_id': id});

  // First: the player plugin only starts in a file's first test, and the
  // first one here listens to the recording.
  group('a voice message', () {
    ConversationComposer composer(WidgetTester tester) =>
        tester.widget(find.byType(ConversationComposer));
    final pauseOrContinue = find.byKey(
      const ValueKey('pause-or-continue-recording'),
    );
    final note = find.byKey(const ValueKey('recording-paused-note'));
    final field = find.byType(TextField);
    List<FileSystemEntity> saved() =>
        Directory('${files.path}/voice_drafts').listSync();

    Future<void> record(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.mic_rounded));
      await until(tester, () => composer(tester).isRecording);
    }

    Future<void> pause(WidgetTester tester) async {
      await tester.tap(pauseOrContinue);
      await until(tester, () => !composer(tester).isRecording);
    }

    Future<void> expectSentOnce(WidgetTester tester, String length) async {
      await tester.tap(find.byTooltip('Send voice message'));
      await until(tester, () => field.evaluate().isNotEmpty);
      await until(tester, () => saved().isEmpty);
      final rows = await tester.runAsync(() => db.query('messages'));
      expect(rows, hasLength(1));
      expect(rows!.single.toString(), contains(length));
      expect(VoiceDraftStore.of('c1'), isNull);
      expect(saved(), isEmpty);
      expect(field, findsOneWidget);
    }

    chatTest('pauses, plays and continues as one message', (tester) async {
      await open(tester);
      await record(tester);
      await pause(tester);
      expect(VoiceDraftStore.of('c1')!.duration.inSeconds, 2);
      expect(note, findsNothing); // they paused it themselves
      expect(field, findsNothing);
      await tester.tap(find.byTooltip('Play voice message'));
      await until(tester, () => playerCalls.contains('resume'));
      expect(find.byTooltip('Pause voice message'), findsOneWidget);
      await tester.tap(find.byTooltip('Pause voice message'));
      await until(tester, () => playerCalls.contains('pause'));
      await tester.tap(find.byTooltip('Play voice message'));
      await settle(tester, 6);

      await tester.tap(pauseOrContinue);
      await until(tester, () => composer(tester).isRecording);
      expect(composer(tester).recordingDuration.inSeconds, greaterThan(1));
      await pause(tester);
      expect(VoiceDraftStore.of('c1')!.duration.inSeconds, 4);
      expect(saved(), hasLength(1));
      await expectSentOnce(tester, '_4');
    });

    chatTest('is still in the chat after leaving, and can be sent', (
      tester,
    ) async {
      await open(tester);
      await record(tester);
      await navigator.currentState!.maybePop();
      await until(tester, () => VoiceDraftStore.of('c1') != null);
      expect(screen, findsNothing);
      expect(recorderCalls, isNot(contains('cancel')));
      expect(await tester.runAsync(() => db.query('messages')), isEmpty);

      VoiceDraftStore.clearMemory(); // as after closing the app
      openChat();
      await until(tester, () => VoiceDraftStore.of('c1') != null);
      expect(field, findsNothing);
      expect(find.text('00:02'), findsOneWidget);
      await expectSentOnce(tester, '_2');
    });

    chatTest('or deleted, with its file', (tester) async {
      await open(tester);
      await record(tester);
      await pause(tester);
      await tester.tap(find.byTooltip('Cancel recording'));
      await until(tester, () => saved().isEmpty);
      expect(VoiceDraftStore.of('c1'), isNull);
      expect(saved(), isEmpty);
      expect(field, findsOneWidget);
    });

    chatTest('sent while recording goes out at once', (tester) async {
      await open(tester);
      await record(tester);
      await expectSentOnce(tester, '_2');
    });

    chatTest('a call pauses and keeps it; it continues after', (tester) async {
      await open(tester);
      await record(tester);
      callActive = true;
      await until(tester, () => !composer(tester).isRecording);
      expect(note, findsOneWidget);
      expect(await tester.runAsync(() => db.query('messages')), isEmpty);

      // During the call it does not start again.
      await tester.tap(pauseOrContinue);
      await settle(tester, 12);
      expect(composer(tester).isRecording, isFalse);
      expect(find.text('You can’t record during a call.'), findsOneWidget);

      callActive = false;
      await tester.tap(pauseOrContinue);
      await until(tester, () => composer(tester).isRecording);
      expect(note, findsNothing);
    });

    chatTest('a call while holding the mic does not send it', (tester) async {
      await open(tester);
      final finger = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.mic_rounded)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await until(tester, () => composer(tester).isRecording);
      callActive = true;
      await until(tester, () => !composer(tester).isRecording);
      await finger.up();
      await settle(tester, 12);
      expect(await tester.runAsync(() => db.query('messages')), isEmpty);
      expect(VoiceDraftStore.of('c1'), isNotNull);
    });

    chatTest('leaving the app pauses it; the notification shade does not', (
      tester,
    ) async {
      await open(tester);
      await record(tester);
      final binding = tester.binding;
      addTearDown(
        () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await settle(tester, 6);
      expect(composer(tester).isRecording, isTrue);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      // Nothing is drawn while hidden: look at what was saved.
      await until(tester, () => VoiceDraftStore.of('c1') != null);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester, 6);
      expect(note, findsOneWidget);
    });

    chatTest('goes with a deleted conversation', (tester) async {
      await open(tester);
      await record(tester);
      deleted('c1');
      await settle(tester);
      await until(tester, () => saved().isEmpty);
      expect(screen, findsNothing);
      expect(VoiceDraftStore.of('c1'), isNull);
      expect(saved(), isEmpty);
    });

    chatTest('fits large Arabic text', (tester) async {
      await open(tester, locale: const Locale('ar'), textScale: 1.6);
      await record(tester);
      expect(tester.takeException(), isNull);
      await pause(tester);
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('متابعة التسجيل'), findsOneWidget);
    });

    chatTest('the seconds count up without redrawing the chat', (
      tester,
    ) async {
      await open(tester);
      await record(tester);
      final from = composer(tester).recordingDuration;
      var redrawn = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is ChatDetailScreen) redrawn++;
      };
      try {
        await until(
          tester,
          () =>
              composer(tester).recordingDuration >=
              from + const Duration(seconds: 2),
        );
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(redrawn, 0);
      await tester.tap(find.byTooltip('Cancel recording'));
      await until(tester, () => !composer(tester).isRecording);
    });
  });

  group('a deleted conversation', () {
    chatTest('another one leaves the open chat alone', (tester) async {
      await open(tester);
      deleted('c2');
      await settle(tester);
      expect(screen, findsOneWidget);
    });

    chatTest('the open one closes, back to the list', (tester) async {
      await open(tester);
      deleted('c1');
      await settle(tester);
      expect(screen, findsNothing);
      expect(find.text('THE LIST'), findsOneWidget);
    });

    chatTest('it closes at once with search open', (tester) async {
      await open(tester);
      await tester.tap(find.byIcon(Icons.search_rounded).first);
      await settle(tester, 8);
      deleted('c1');
      await settle(tester);
      expect(screen, findsNothing);
      expect(find.text('THE LIST'), findsOneWidget);
    });

    chatTest('under its info page: Back then goes to the list', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('chat-info-button')));
      await settle(tester);
      deleted('c1');
      await settle(tester);
      expect(find.byType(ConversationManagementScreen), findsOneWidget);
      navigator.currentState!.pop();
      await settle(tester);
      expect(screen, findsNothing);
      expect(find.text('THE LIST'), findsOneWidget);
    });
  });

  group('P0 of the design review', () {
    /// "c1" as a direct chat with Sara, who answered my message.
    Future<void> openDirect(WidgetTester tester, Locale locale) async {
      await open(tester, locale: locale);
      navigator.currentState!.pop();
      await settle(tester, 8);
      await tester.runAsync(() async {
        await db.update('conversations', {
          'type': 'DIRECT',
        }, where: "id = 'c1'");
        await seed('needle one');
        await db.insert('messages', {
          'local_id': 's2',
          'conversation_id': 'c1',
          'sender_id': 'sara',
          'seq_id': 2,
          'text': 'the answer',
          'reply_to_seq_id': 1,
          'status': 'SENT',
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      });
      ChatStreakStore.update('c1', [
        DateTime.now(),
        DateTime.now().subtract(const Duration(days: 1)),
      ]);
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => ChatDetailScreen(
              service: chat,
              chat: ChatConversation(
                id: 'c1',
                name: 'Sara',
                avatarUrl: '',
                lastMessage: '',
                timestamp: DateTime.now(),
                unreadCount: 0,
                isOnline: false,
                type: ChatType.direct,
              ),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    chatTest('a reply to me says so in Arabic', (tester) async {
      await openDirect(tester, const Locale('ar'));
      expect(find.text('أنت'), findsOneWidget);
      expect(find.text('You'), findsNothing);
    });

    chatTest('direct chat: the streak is beside the name', (tester) async {
      await openDirect(tester, const Locale('en'));
      final badge = find.descendant(
        of: find.byType(ChatStreakBadge),
        matching: find.byType(Text),
      );
      final header = find.descendant(
        of: find.byKey(const ValueKey('chat-header')),
        matching: find.byType(ContentText),
      );
      final name = tester.getRect(header.first);
      final chip = tester.getRect(badge.first);
      expect(chip.center.dy, closeTo(name.center.dy, 4));
      expect(chip.left, greaterThan(name.right));
    });

    chatTest('narrow, large text: the streak leaves the line to the name', (
      tester,
    ) async {
      await openDirect(tester, const Locale('en'));
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      await settle(tester, 8);
      Finder inHeader(Finder f) => find.descendant(
        of: find.byKey(const ValueKey('chat-header')),
        matching: f,
      );
      Rect name() =>
          tester.getRect(inHeader(find.byType(ContentText)).first);
      Rect chip() => tester.getRect(inHeader(find.textContaining('🔥')));
      // Both fit: side by side, even with large text.
      expect(chip().center.dy, closeTo(name().center.dy, 4));

      final whole = name().width;
      tester.view.physicalSize = const Size(270, 740);
      await settle(tester, 8);
      expect(chip().top, greaterThanOrEqualTo(name().bottom - 1));
      expect(name().width, whole, reason: 'the name is not cut');
    });

    chatTest('info of a person: things to do, no roles', (tester) async {
      await openDirect(tester, const Locale('en'));
      await tester.tap(find.byKey(const ValueKey('chat-info-button')));
      await settle(tester);
      expect(find.textContaining('role'), findsNothing);
      expect(find.text('Direct conversation'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('direct-pin')));
      await settle(tester, 8);
      expect(ChatListMarks.isPinned('c1'), isTrue);
      expect(find.text('Unpin'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('direct-search')));
      await settle(tester, 12);
      expect(find.byTooltip('Close search'), findsOneWidget);
    });

    chatTest('shared media speaks Arabic', (tester) async {
      await openDirect(tester, const Locale('ar'));
      await tester.tap(find.byKey(const ValueKey('chat-info-button')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('direct-media')));
      await settle(tester);
      expect(find.text('المستندات'), findsOneWidget);
      expect(find.text('لم تُشارك وسائط بعد'), findsOneWidget);
      expect(
        find.textContaining(RegExp('Media|Docs|Links|items|Sent by')),
        findsNothing,
      );
    });
  });

  group('the top bar', () {
    final message = find.text('needle one', findRichText: true);

    chatTest('Copy is by the message on a 360 phone, large text too', (
      tester,
    ) async {
      String? copied;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      await openWithMessage(
        tester,
        360,
        locale: const Locale('ar'),
        textScale: 1.6,
      );
      await tester.longPress(message);
      await settle(tester, 6);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('نسخ النص'));
      await settle(tester, 6);
      expect(copied, 'needle one');
    });

    chatTest('and on a very narrow one, selecting or not', (tester) async {
      await openWithMessage(tester, 320);
      await tester.longPress(message);
      await settle(tester, 6);
      expect(tester.takeException(), isNull);
      expect(find.text('Copy text'), findsOneWidget);
      await tester.tap(find.text('Select'));
      await settle(tester, 8);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('selection-copy')), findsOneWidget);
      expect(find.byTooltip('Delete message'), findsOneWidget);
    });

    chatTest('one flat bar: the name gets the room, nothing shows behind', (
      tester,
    ) async {
      await openWithMessage(tester, 320);
      final header = find.byKey(const ValueKey('chat-header-bar'));
      expect(
        find.descendant(
          of: header,
          matching: find.byType(NexusFloatingSurface),
        ),
        findsNothing,
      );
      for (final tip in ['Back', 'Search conversation']) {
        final size = tester.getSize(find.byTooltip(tip));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      expect(find.byType(NexusEdgeFade), findsNothing);
      final bar = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('chat-composer-bar')),
      );
      expect((bar.decoration as BoxDecoration).color!.a, 1);
    });

    chatTest('search takes its place: one row, one way back', (tester) async {
      await openWithMessage(tester, 360);
      final bar = find.byKey(const ValueKey('chat-header-bar'));
      final before = tester.getSize(bar).height;
      await tester.tap(find.byTooltip('Search conversation'));
      await settle(tester, 8);
      expect(find.byTooltip('Back'), findsNothing);
      expect(find.byTooltip('Close search'), findsOneWidget);
      expect(tester.getSize(bar).height, lessThanOrEqualTo(before + 8));
      expect(find.byTooltip('Previous match'), findsNothing);

      await tester.enterText(find.byType(TextField).first, 'needle');
      await settle(tester);
      // Still one row; a single match needs no arrows.
      expect(find.text('1/1'), findsOneWidget);
      expect(find.byTooltip('Previous match'), findsNothing);
      expect(tester.getSize(bar).height, lessThanOrEqualTo(before + 8));
      await tester.tap(find.byTooltip('Close search'));
      await settle(tester, 8);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.text('c1'), findsOneWidget); // the chat's name
    });
  });

  group('a refused message', () {
    for (final (code, english, arabic) in [
      (
        'UNAUTHORIZED',
        'You can’t send messages in this chat. You may no longer be a member.',
        'لا يمكنك إرسال رسائل في هذه المحادثة. ربما لم تعد عضوًا فيها.',
      ),
      (
        'STORAGE_FAILED',
        'Could not send the message.',
        'تعذّر إرسال الرسالة.',
      ),
    ]) {
      for (final ar in [false, true]) {
        chatTest('$code is explained in ${ar ? 'Arabic' : 'English'}', (
          tester,
        ) async {
          await open(tester, locale: Locale(ar ? 'ar' : 'en'));
          await tester.enterText(find.byType(TextField).first, 'hello');
          await settle(tester, 4);
          await tester.tap(find.byIcon(Icons.send_rounded).first);
          await settle(tester, 12);
          final sent = frames.lastWhere((f) => f['type'] == 'SEND_MESSAGE');
          socket.receive({
            'type': 'SEND_ACK',
            'local_id': sent['local_id'],
            'status': 'FAILED',
            'error_code': code,
          });
          await settle(tester, 12);
          expect(find.text(ar ? arabic : english), findsOneWidget);
          expect(find.textContaining(code), findsNothing);
        });
      }
    }
  });

  chatTest('scrolling back shows one date at a time', (tester) async {
    await open(tester);
    navigator.currentState!.pop();
    await settle(tester, 8);
    await tester.runAsync(() async {
      final noon = DateTime.now().copyWith(hour: 12, minute: 0);
      for (var i = 0; i < 36; i++) {
        final at = noon
            .subtract(Duration(days: 2 - i ~/ 12))
            .copyWith(minute: i)
            .toUtc()
            .toIso8601String();
        await db.insert('messages', {
          'local_id': 'd$i',
          'conversation_id': 'c1',
          'sender_id': 'me',
          'seq_id': i + 1,
          'text': 'line $i',
          'status': 'SENT',
          'created_at': at,
          'updated_at': at,
        });
      }
    });
    openChat();
    await settle(tester);

    final floating = find.byKey(const ValueKey('floating-day'));
    final date = find.descendant(of: floating, matching: find.byType(Text));
    final dates = <String>{};
    var floated = 0, hidden = 0;
    final finger = await tester.startGesture(const Offset(170, 200));
    for (var i = 0; i < 100; i++) {
      await finger.moveBy(const Offset(0, 11));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      final opacity = tester
          .widget<AnimatedOpacity>(
            find.ancestor(of: floating, matching: find.byType(AnimatedOpacity)),
          )
          .opacity;
      if (opacity == 0) {
        hidden++;
        continue;
      }
      floated++;
      final label = tester.widget<Text>(date).data!;
      dates.add(label);
      final pill = tester.getRect(date);
      for (final other in find.textContaining('day').evaluate()) {
        final box = other.renderObject! as RenderBox;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        if (rect == pill) continue;
        expect(rect.overlaps(pill), isFalse, reason: 'step $i');
        if ((other.widget as Text).data == label) {
          expect(rect.top, lessThan(pill.top), reason: 'step $i: twice');
        }
      }
    }
    await finger.up();
    await settle(tester, 8);
    expect(floated, greaterThan(20));
    expect(hidden, greaterThan(5));
    expect(dates, contains('Yesterday'));
    expect(dates, hasLength(2), reason: 'and the day before it');
  });

  group('unsent messages', () {
    final banner = find.byKey(const ValueKey('pending-offline-banner'));

    chatTest('one failed message: only its own buttons, finger-sized', (
      tester,
    ) async {
      await open(tester, failed: 1);
      expect(banner, findsNothing);
      for (final label in ['Retry', 'Delete']) {
        final target = find.ancestor(
          of: find.text(label),
          matching: find.byType(InkWell),
        );
        final size = tester.getSize(target.first);
        expect(size.height, greaterThanOrEqualTo(48), reason: label);
        expect(size.width, greaterThanOrEqualTo(48), reason: label);
      }
    });

    chatTest('two: a small bar resends both', (tester) async {
      await open(tester, failed: 2);
      // The test font is about twice as wide as the app's.
      tester.view.physicalSize = const Size(440, 700) * 2;
      await settle(tester, 4);
      expect(banner, findsOneWidget);
      expect(find.text('2 messages waiting to send'), findsOneWidget);
      expect(tester.getSize(banner).height, lessThanOrEqualTo(64));
    });

    chatTest('large Arabic text does not take over the chat', (tester) async {
      await open(
        tester,
        failed: 2,
        locale: const Locale('ar'),
        textScale: 1.6,
      );
      expect(banner, findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(banner).height, lessThan(200));
      // Under the sentence, not squeezed beside it.
      final sentence = find.descendant(
        of: banner,
        matching: find.textContaining('بانتظار'),
      );
      expect(
        tester.getRect(find.text('إعادة إرسال الكل')).top,
        greaterThanOrEqualTo(tester.getRect(sentence).bottom),
      );
    });
  });

  group('a very long message', () {
    String lines(int n, {int? wordAt}) => [
      for (var i = 1; i <= n; i++) i == wordAt ? 'line $i needle' : 'line $i',
    ].join('\n');
    final bubbleText = find.textContaining('line 1\n', findRichText: true);
    final more = find.textRange.ofSubstring('Read more');
    String shown(WidgetTester tester) =>
        tester.widget<RichText>(bubbleText).text.toPlainText();

    Future<void> openWith(
      WidgetTester tester,
      String text, {
      int after = 2,
      Locale locale = const Locale('en'),
      double textScale = 1,
    }) async {
      await open(tester, locale: locale, textScale: textScale);
      navigator.currentState!.pop();
      await settle(tester, 8);
      tester.view.physicalSize = const Size(360, 740) * 2;
      await tester.runAsync(() async {
        for (var i = 0; i < 12 + 1 + after; i++) {
          final at = DateTime.now()
              .toUtc()
              .subtract(Duration(minutes: 60 - i))
              .toIso8601String();
          await db.insert('messages', {
            'local_id': 'm$i',
            'conversation_id': 'c1',
            'sender_id': 'me',
            'seq_id': i + 1,
            'text': i == 12 ? text : 'short $i',
            'status': 'SENT',
            'created_at': at,
            'updated_at': at,
          });
        }
      });
      openChat();
      await settle(tester);
    }

    chatTest('shows its start; Read more opens it in place', (tester) async {
      await openWith(tester, lines(60));
      expect(shown(tester), contains('line 15…'));
      expect(shown(tester), isNot(contains('line 16')));

      final before = tester.getTopLeft(bubbleText).dy;
      await tester.tapOnText(more);
      await tester.pump();
      // Not even one frame with the lines somewhere else.
      expect(tester.getTopLeft(bubbleText).dy, closeTo(before, 30));
      await settle(tester, 10);
      expect(tester.getTopLeft(bubbleText).dy, closeTo(before, 1));
      expect(shown(tester), contains('line 60'));
      expect(more, findsNothing);

      // It stays open after scrolling away and back.
      final list = find.byType(CustomScrollView).last;
      await tester.drag(list, const Offset(0, -3000));
      await settle(tester, 8);
      await tester.drag(list, const Offset(0, 700));
      await settle(tester, 8);
      expect(shown(tester), contains('line 60'));
    });

    chatTest('one a little over the limit is shown whole', (tester) async {
      await openWith(tester, lines(20));
      expect(shown(tester), contains('line 20'));
      expect(more, findsNothing);
    });

    chatTest('a wrapped Arabic one collapses too, large text', (tester) async {
      await openWith(
        tester,
        'line 1\n${'ملخص المحاضرة كلام طويل للتجربة ' * 40}',
        locale: const Locale('ar'),
        textScale: 1.6,
      );
      expect(shown(tester), endsWith('…\nقراءة المزيد'));
      expect(tester.takeException(), isNull);
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, 250),
      );
      await settle(tester, 6);
      final before = tester.getTopLeft(bubbleText).dy;
      await tester.tapOnText(find.textRange.ofSubstring('قراءة المزيد'));
      await settle(tester, 10);
      expect(tester.getTopLeft(bubbleText).dy, closeTo(before, 1));
      expect(shown(tester), isNot(contains('قراءة المزيد')));
    });

    chatTest('a link cut by the end still opens whole', (tester) async {
      await openWith(tester, '${lines(14)}\nhttps://e.com/${'abcdef/' * 60}');
      final links = <String>[];
      tester.widget<RichText>(bubbleText).text.visitChildren((span) {
        if (span is TextSpan && (span.text ?? '').startsWith('https')) {
          links.add(span.text!);
        }
        return true;
      });
      expect(links, hasLength(1));
      expect(more, findsOne);
    });

    chatTest('Copy takes all of it; selecting does not open it', (
      tester,
    ) async {
      String? copied;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      await openWith(tester, lines(60));
      await tester.longPress(find.text('short 14', findRichText: true));
      await settle(tester, 6);
      await tester.tap(find.text('Select'));
      await settle(tester, 6);
      // The last line on the left is "Read more".
      final text = tester.getRect(bubbleText);
      await tester.tapAt(text.bottomLeft + const Offset(20, -8));
      await settle(tester, 6);
      expect(shown(tester), isNot(contains('line 16')));
      await tester.tap(
        find.text('short 14', findRichText: true),
        warnIfMissed: false, // the row takes the taps while selecting
      );
      await settle(tester, 6);
      await tester.tap(find.byKey(const ValueKey('selection-copy')));
      await settle(tester, 6);
      expect(copied, lines(60));
    });

    chatTest('search opens it when the word is hidden, and goes to the word', (
      tester,
    ) async {
      await openWith(tester, lines(60, wordAt: 40));
      await tester.tap(find.byIcon(Icons.search_rounded).first);
      await settle(tester, 6);
      await tester.enterText(find.byType(TextField).first, 'needle');
      await settle(tester, 40);
      final text = tester.renderObject<RenderParagraph>(bubbleText);
      final at = text.text.toPlainText().indexOf('needle');
      final rect = text
          .getBoxesForSelection(
            TextSelection(baseOffset: at, extentOffset: at + 6),
          )
          .first
          .toRect()
          .shift(text.localToGlobal(Offset.zero));
      expect(rect.top, greaterThan(100));
      expect(rect.bottom, lessThan(660));
      await tester.tap(find.byTooltip('Close search'));
      await settle(tester, 10);
      expect(shown(tester), contains('line 60'));
    });

    chatTest('search leaves it closed when the word is in sight', (
      tester,
    ) async {
      await openWith(tester, lines(60, wordAt: 3));
      await tester.tap(find.byIcon(Icons.search_rounded).first);
      await settle(tester, 6);
      await tester.enterText(find.byType(TextField).first, 'needle');
      await settle(tester, 40);
      expect(shown(tester), isNot(contains('line 16')));
    });
  });
}
