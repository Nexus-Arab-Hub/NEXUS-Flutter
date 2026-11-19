import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/main_layout.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

void main() {
  testWidgets('incoming direct messages omit the sender name and avatar', (
    tester,
  ) async {
    await tester.pumpWidget(_chat(_incoming(text: 'Hello there')));

    expect(find.text('Hello there', findRichText: true), findsOneWidget);
    expect(find.text('Ada Lovelace', findRichText: true), findsNothing);
    expect(find.byType(NexusPersonAvatar), findsNothing);
  });

  testWidgets('a group run shows its sender only on the first message', (
    tester,
  ) async {
    await tester.pumpWidget(
      _chat(_incoming(text: 'First in the run'), isGroup: true),
    );

    expect(find.text('Ada Lovelace', findRichText: true), findsOneWidget);
    expect(find.byType(NexusPersonAvatar), findsOneWidget);
    final firstTextLeft = tester
        .getTopLeft(find.text('First in the run', findRichText: true))
        .dx;

    await tester.pumpWidget(
      _chat(
        _incoming(text: 'Next in the run'),
        isGroup: true,
        showSenderHeader: false,
        groupedWithPrevious: true,
      ),
    );

    final nextText = find.text('Next in the run', findRichText: true);
    expect(nextText, findsOneWidget);
    expect(tester.getTopLeft(nextText).dx, firstTextLeft);
    expect(find.text('Ada Lovelace', findRichText: true), findsNothing);
    expect(find.byType(NexusPersonAvatar), findsNothing);
  });

  testWidgets('unloaded photos do not display the raw image filename', (
    tester,
  ) async {
    const fileName = 'IMG_20261118_123456.jpg';
    await tester.pumpWidget(
      _chat(
        _incoming(
          text: fileName,
          attachment: const ChatAttachment(
            assetId: 'photo-1',
            fileName: fileName,
            mimeType: 'image/jpeg',
            sizeBytes: 128,
          ),
        ),
      ),
    );

    expect(find.text('Loading photo…'), findsOneWidget);
    expect(find.text(fileName, findRichText: true), findsNothing);
  });

  test('photo frames use known dimensions or the legacy aspect ratio', () {
    expect(chatPhotoFrameSize(300, 1200, 800), const Size(300, 200));
    final legacy = chatPhotoFrameSize(220, null, null);
    expect(legacy.width, 220);
    expect(legacy.height, closeTo(145, .001));
    expect(chatPhotoFrameSize(220, 0, 800), legacy);
  });

  test('photo frames bound the height of extreme aspect ratios', () {
    expect(chatPhotoFrameSize(280, 1600, 400), const Size(280, 120));
    expect(chatPhotoFrameSize(420, 400, 1600), const Size(360, 360));
  });

  testWidgets('stickers keep their 150 by 150 footprint when bytes arrive', (
    tester,
  ) async {
    final sticker = _incoming(
      attachment: const ChatAttachment(
        assetId: 'sticker-1',
        fileName: 'sticker_star.png',
        mimeType: 'image/png',
        sizeBytes: 68,
      ),
    );
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2ZsAAAAASUVORK5CYII=',
    );
    final frame = find.descendant(
      of: find.byType(ConversationMessageBubble),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is SizedBox && widget.width == 150 && widget.height == 150,
      ),
    );

    await tester.pumpWidget(_chat(sticker));
    expect(tester.getSize(frame), const Size(150, 150));

    await tester.pumpWidget(_chat(sticker, inlineImageBytes: bytes));
    expect(find.byType(Image), findsOneWidget);
    expect(tester.getSize(frame), const Size(150, 150));
  });

  testWidgets('fractional swipes share expansion between adjacent tabs', (
    tester,
  ) async {
    await tester.pumpWidget(_tabBar(page: 0));
    final expanded = _tabWidth(tester, 'Home');
    final collapsed = _tabWidth(tester, 'Chats');
    expect(expanded, greaterThan(collapsed));
    final halfway = (expanded + collapsed) / 2;

    await tester.pumpWidget(_tabBar(page: .5));
    expect(_tabWidth(tester, 'Home'), closeTo(halfway, .01));
    expect(_tabWidth(tester, 'Workspaces'), closeTo(halfway, .01));
    expect(_tabWidth(tester, 'Chats'), closeTo(collapsed, .01));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('tapping a distant tab skips the middle tab expansion', (
    tester,
  ) async {
    await tester.pumpWidget(_tabBar(page: 0));
    final expanded = _tabWidth(tester, 'Home');
    final collapsed = _tabWidth(tester, 'Workspaces');
    expect(expanded, greaterThan(collapsed));
    final halfway = (expanded + collapsed) / 2;

    await tester.pumpWidget(_tabBar(page: 1, tapTarget: 2));
    expect(_tabWidth(tester, 'Home'), closeTo(halfway, .01));
    expect(_tabWidth(tester, 'Workspaces'), closeTo(collapsed, .01));
    expect(_tabWidth(tester, 'Chats'), closeTo(halfway, .01));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Widget _tabBar({required double page, int? tapTarget}) {
  return MaterialApp(
    home: Scaffold(
      bottomNavigationBar: ChatTabBar(
        page: page,
        selectedIndex: tapTarget ?? 0,
        tapTarget: tapTarget,
        onTap: (_) {},
      ),
    ),
  );
}

double _tabWidth(WidgetTester tester, String label) {
  final tab = find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  );
  return tester.getSize(tab).width;
}

ChatMessage _incoming({String? text, ChatAttachment? attachment}) {
  return ChatMessage(
    localId: 'message-1',
    conversationId: 'conversation-1',
    senderId: 'user-1',
    senderName: 'Ada Lovelace',
    isMe: false,
    kind: attachment == null
        ? ChatMessageKind.text
        : ChatMessageKind.attachment,
    text: text,
    attachment: attachment,
    status: ChatMessageStatus.sent,
    createdAt: DateTime.utc(2026, 11, 18, 12),
  );
}

Widget _chat(
  ChatMessage message, {
  bool isGroup = false,
  bool showSenderHeader = true,
  bool groupedWithPrevious = false,
  Uint8List? inlineImageBytes,
}) {
  return MaterialApp(
    home: Scaffold(
      body: ConversationMessageBubble(
        message: message,
        isHighlighted: false,
        searchQuery: '',
        onRetry: () {},
        isGroup: isGroup,
        showSenderHeader: showSenderHeader,
        groupedWithPrevious: groupedWithPrevious,
        inlineImageBytes: inlineImageBytes,
      ),
    ),
  );
}
