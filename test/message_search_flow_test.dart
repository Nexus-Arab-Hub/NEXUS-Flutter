import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/screens/chat_screen.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/user_avatar_cache.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/conversation_search_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'chat_history_paging_test.dart'
    show jwtFor, openSeededDb, offlineService, HangingAvatarNetwork, NoStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  for (final wide in [false, true]) {
    testWidgets('offline exact hit, navigation and return (wide=$wide)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
      UserAvatarCache.instance = UserAvatarCache(
        network: HangingAvatarNetwork(),
        store: NoStore(),
      );
      tester.view.physicalSize = Size(wide ? 1280 : 420, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final name in [
        'xyz.luan/audioplayers',
        'xyz.luan/audioplayers.global',
        'com.llfbandit.record/messages',
        'dexterous.com/flutter/local_notifications',
        'plugins.flutter.io/path_provider',
      ]) {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          MethodChannel(name),
          (_) async => null,
        );
      }
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exception is MissingPluginException ||
            details.exception.runtimeType.toString() ==
                'MissingPlatformDirectoryException') {
          return;
        }
        original?.call(details);
      };
      addTearDown(() => FlutterError.onError = original);
      late Database db;
      late ChatService service;
      var requests = 0;
      await tester.runAsync(() async {
        db = await openSeededDb();
        await db.execute(
          "UPDATE messages SET text='needle needle' WHERE seq_id IN (3,150)",
        );
        service = offlineService(
          MockClient((_) {
            requests++;
            return Future.value(http.Response('', 503));
          }),
        );
      });
      Future<void> settle() async {
        for (var i = 0; i < 18; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 18)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      Finder active(int seq) => find.byWidgetPredicate(
        (w) =>
            w is ConversationMessageBubble &&
            w.isActiveSearchMatch &&
            w.message.seqId == seq,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ChatScreen(service: service)),
        ),
      );
      await settle();
      final initial = requests;
      await tester.enterText(find.byType(TextField).first, 'missing');
      await tester.enterText(find.byType(TextField).first, 'needle');
      await settle();
      expect(find.byKey(const ValueKey('hit-m3')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hit-m3')));
      await settle();
      expect(active(3), findsOneWidget);
      expect(requests, initial);
      if (wide) {
        await tester.tap(find.byKey(const ValueKey('hit-m150')));
        await settle();
        expect(active(150), findsOneWidget);
        expect(requests, initial);
      }
      await tester.tap(find.byTooltip('Search conversation'));
      await settle();
      final field = find.descendant(
        of: find.byType(ConversationSearchBar),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, 'needle');
      await settle();
      expect(active(150), findsOneWidget);
      expect(
        tester
            .widget<ConversationSearchBar>(find.byType(ConversationSearchBar))
            .matchCount,
        2,
      );
      await tester.tap(find.byTooltip('Previous match'));
      await settle();
      expect(active(3), findsOneWidget);
      expect(
        tester
            .widget<ConversationSearchBar>(find.byType(ConversationSearchBar))
            .onPrevious,
        isNull,
      );
      await tester.enterText(field, 'not here');
      await tester.enterText(field, '');
      await settle();
      expect(active(3), findsNothing);
      await tester.tap(find.byTooltip('Close search'));
      await settle();
      if (!wide) {
        await tester.binding.handlePopRoute();
        await settle();
        expect(find.byKey(const ValueKey('hit-m3')), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller
              ?.text,
          'needle',
        );
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await service.dispose();
        await db.close();
      });
      FlutterError.onError = original;
      await tester.pump(const Duration(minutes: 2));
    });
  }
}
