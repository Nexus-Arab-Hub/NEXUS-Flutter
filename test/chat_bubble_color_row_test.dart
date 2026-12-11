import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/profile_screen.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/widgets/chat_theme.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NoCacheUsersDao extends UsersDao {
  const NoCacheUsersDao();

  @override
  Future<void> upsertUser(UserRow user) async {}
}

String fakeJwt(String userId) {
  String part(Map<String, Object> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.'
      '${part({'sub': userId, 'exp': 4102444800})}.sig';
}

ChatMessage mine() => ChatMessage(
      localId: 'm1',
      clientLabel: 'c1',
      conversationId: 'c1',
      senderId: 'me',
      senderName: 'Me',
      senderUsername: 'me',
      senderAvatar: '',
      isMe: true,
      kind: ChatMessageKind.text,
      isDeleted: false,
      text: 'hello',
      status: ChatMessageStatus.sent,
      seqId: 1,
      createdAt: DateTime(2026, 11, 23, 9),
    );

/// Gradient colours drawn inside [of], ignoring opacity.
List<List<int>> gradientsIn(WidgetTester tester, Finder of) {
  final out = <List<int>>[];
  for (final e in find
      .descendant(of: of, matching: find.byWidgetPredicate((_) => true))
      .evaluate()) {
    final w = e.widget;
    final Decoration? d = w is DecoratedBox
        ? w.decoration
        : w is Container
            ? w.decoration
            : w is AnimatedContainer
                ? w.decoration
                : null;
    final g = d is BoxDecoration
        ? d.gradient
        : d is ShapeDecoration
            ? d.gradient
            : null;
    if (g is LinearGradient) {
      out.add([
        for (final c in g.colors)
          c.withValues(alpha: 1).toARGB32(),
      ]);
    }
  }
  return out;
}

List<int> opaque(List<Color> colors) =>
    [for (final c in colors) c.withValues(alpha: 1).toARGB32()];

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': fakeJwt('u1')});
    SharedPreferences.setMockInitialValues({});
    CurrentUserProfileStore.clear();
    ChatThemeStore.resetForTesting();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pumpProfile(WidgetTester tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 1200) * 2;
    addTearDown(tester.view.reset);
    final client = MockClient((request) async {
      if (request.url.path == '/api/v1/users/u1') {
        return http.Response(
          jsonEncode({'id': 'u1', 'username': 'sara', 'display_name': 'Sara'}),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ProfileScreen(
          userService: UserService(
            client: client,
            usersDao: const NoCacheUsersDao(),
          ),
        ),
      ),
    ));
    await settle(tester);
  }

  Finder swatches() => find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('chat-theme-'),
      );

  List<int> rowSwatch(WidgetTester tester) {
    final swatch =
        tester.widget<AnimatedContainer>(find.byKey(ChatThemePicker.swatchKey));
    final gradient = (swatch.decoration! as BoxDecoration).gradient!;
    expect(
      find.descendant(
        of: find.byKey(ChatThemePicker.rowKey),
        matching: find.byKey(ChatThemePicker.swatchKey),
      ),
      findsOneWidget,
      reason: 'the swatch sits in the collapsed row',
    );
    return opaque((gradient as LinearGradient).colors);
  }

  testWidgets('Profile opens with one collapsed "Chat bubble color" row '
      'showing the applied colour', (tester) async {
    await pumpProfile(tester);

    expect(find.text('Chat bubble color'), findsOneWidget);
    expect(find.text('Maroon'), findsOneWidget);
    expect(find.text('Chat theme'), findsNothing, reason: 'old unclear label');
    expect(swatches(), findsNothing, reason: 'chooser starts collapsed');
    expect(rowSwatch(tester), opaque(chatBubbleColors(0, dark: false)));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('tapping the row opens the full chooser; tapping again closes '
      'it', (tester) async {
    await pumpProfile(tester);

    await tester.tap(find.byKey(ChatThemePicker.rowKey));
    await settle(tester);
    expect(swatches(), findsNWidgets(kChatThemes.length));
    expect(tester.getSize(find.byKey(const ValueKey('chat-theme-0'))),
        const Size(48, 48),
        reason: 'the existing full-size swatches');

    await tester.tap(find.byKey(ChatThemePicker.rowKey));
    await settle(tester);
    expect(swatches(), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('choosing a colour collapses the chooser, shows it in the row, '
      'saves it, and my chat bubbles use the same colour', (tester) async {
    await pumpProfile(tester);
    const ocean = 2;
    expect(kChatThemes[ocean].name, 'Ocean');

    await tester.tap(find.byKey(ChatThemePicker.rowKey));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('chat-theme-$ocean')));
    await settle(tester);

    expect(swatches(), findsNothing, reason: 'back to the compact row');
    expect(find.text('Ocean'), findsOneWidget);
    final swatch = rowSwatch(tester);
    expect(swatch, opaque(chatBubbleColors(ocean, dark: false)));
    expect(ChatThemeStore.selected.value, ocean);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('nexus_chat_theme'), ocean);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));

    // A message of mine, given the colours the chat screen passes for the
    // stored theme, is drawn in exactly the swatch's colours.
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConversationMessageBubble(
          message: mine(),
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          onDeleteUnsent: () {},
          themeColors:
              chatBubbleThemeColors(ChatThemeStore.selected.value),
        ),
      ),
    ));
    await tester.pump();
    final bubble = gradientsIn(tester, find.byType(ConversationMessageBubble));
    expect(bubble, anyElement(equals(swatch)));
  });

  testWidgets('the default Maroon swatch matches the default bubble, in '
      'light and dark', (tester) async {
    for (final dark in [false, true]) {
      NexusThemeController.instance.value = dark;
      addTearDown(() => NexusThemeController.instance.value = false);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: NexusThemeScope(
            builder: (context, _) => ConversationMessageBubble(
              message: mine(),
              isHighlighted: false,
              searchQuery: '',
              onRetry: () {},
              onDeleteUnsent: () {},
              themeColors: chatBubbleThemeColors(0),
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        gradientsIn(tester, find.byType(ConversationMessageBubble)),
        anyElement(equals(opaque(chatBubbleColors(0, dark: dark)))),
        reason: dark ? 'dark' : 'light',
      );
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
