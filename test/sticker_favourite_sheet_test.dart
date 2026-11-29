import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WhatsApp-style flow: tapping a sticker in a chat opens a sheet with the
/// sticker and one Add / Remove favourites button.
void main() {
  final bytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2ZsAAAAASUVORK5CYII=',
  );

  ChatMessage sticker() => ChatMessage(
        localId: 'sticker-message',
        conversationId: 'conversation-1',
        senderId: 'user-1',
        senderName: 'Ada',
        isMe: false,
        kind: ChatMessageKind.attachment,
        attachment: const ChatAttachment(
          assetId: 'sticker-1',
          fileName: 'sticker_star.png',
          mimeType: 'image/png',
          sizeBytes: 68,
        ),
        status: ChatMessageStatus.sent,
        createdAt: DateTime.utc(2026, 11, 29, 12),
      );

  Widget bubble({
    required ValueChanged<ChatMessage>? onToggle,
    bool selectionMode = false,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: ConversationMessageBubble(
          message: sticker(),
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          inlineImageBytes: bytes,
          onToggleFavouriteSticker: onToggle,
          selectionMode: selectionMode,
        ),
      ),
    );
  }

  final stickerImage = find.descendant(
    of: find.byType(ConversationMessageBubble),
    matching: find.byType(Image),
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('tapping a sticker opens the favourites sheet; its button '
      'toggles the sticker', (tester) async {
    final toggled = <String>[];
    await tester.pumpWidget(bubble(onToggle: (m) => toggled.add(m.localId)));

    await tester.tap(stickerImage);
    // The sheet waits for the saved favourites (device storage) first.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('sticker-sheet-image')), findsOneWidget);
    final button = find.byKey(const ValueKey('sticker-sheet-favourite'));
    expect(button, findsOneWidget);
    // Not saved yet: the button offers to add it.
    expect(find.text('Add to favourites'), findsOneWidget);

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(toggled, ['sticker-message']);
    expect(find.byKey(const ValueKey('sticker-sheet-image')), findsNothing,
        reason: 'the sheet closes after the choice');
  });

  testWidgets('no sheet without a favourites action or while selecting',
      (tester) async {
    await tester.pumpWidget(bubble(onToggle: null));
    await tester.tap(stickerImage);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sticker-sheet-image')), findsNothing);

    await tester.pumpWidget(bubble(onToggle: (_) {}, selectionMode: true));
    await tester.tap(stickerImage, warnIfMissed: false);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sticker-sheet-image')), findsNothing);
  });
}
