import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

ChatMessage photo(String text, {String fileName = 'IMG_1.jpg', bool isMe = true}) =>
    ChatMessage(
      localId: 'm1',
      clientLabel: 'c1',
      conversationId: 'c1',
      senderId: isMe ? 'me' : 'other',
      senderName: 'Me',
      senderUsername: 'me',
      senderAvatar: '',
      isMe: isMe,
      kind: ChatMessageKind.attachment,
      isDeleted: false,
      text: text,
      status: ChatMessageStatus.sent,
      seqId: 2,
      createdAt: DateTime(2026, 12, 8, 21, 19),
      attachment: ChatAttachment(
        assetId: 'asset-1',
        fileName: fileName,
        mimeType: 'image/jpeg',
        sizeBytes: 10,
        pixelWidth: 400,
        pixelHeight: 300,
        uploadState: ChatUploadState.uploaded,
      ),
    );

void main() {
  group('messageCaption', () {
    test('the text is the caption', () {
      expect(messageCaption(photo('At the beach')), 'At the beach');
      expect(messageCaption(photo('شوفي دي')), 'شوفي دي');
    });

    test('a message sent with no caption carries its file name: none', () {
      expect(messageCaption(photo('IMG_1.jpg')), isNull);
      expect(messageCaption(photo('')), isNull);
      expect(messageCaption(photo('asset-1')), isNull);
      expect(messageCaption(photo('Attachment')), isNull);
    });

    test('name not known yet: a file-name text is the name', () {
      expect(messageCaption(photo('IMG_9.jpg', fileName: 'asset-1')), isNull);
      expect(messageCaption(photo('nice view', fileName: 'asset-1')), 'nice view');
    });

    test('text messages have no caption', () {
      final m = photo('hello');
      expect(
        messageCaption(ChatMessage(
          localId: 't',
          clientLabel: 't',
          conversationId: 'c1',
          senderId: 'me',
          senderName: 'Me',
          senderUsername: 'me',
          senderAvatar: '',
          isMe: true,
          kind: ChatMessageKind.text,
          isDeleted: false,
          text: m.text,
          status: ChatMessageStatus.sent,
          createdAt: m.createdAt,
        )),
        isNull,
      );
    });
  });

  test('looksLikeFileName', () {
    expect(looksLikeFileName('IMG_20.jpg'), isTrue);
    expect(looksLikeFileName('My notes.pdf'), isTrue);
    expect(looksLikeFileName('hello there'), isFalse);
    expect(looksLikeFileName('see you.'), isFalse);
  });

  Future<void> pump(WidgetTester tester, ChatMessage m) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConversationMessageBubble(
          message: m,
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          onDeleteUnsent: () {},
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('a captioned photo shows the caption under it, as wide as the '
      'photo', (tester) async {
    const long = 'A long caption that would run far wider than the photo if '
        'it were allowed to stretch the bubble across the screen';
    await pump(tester, photo(long));
    final caption = find.byKey(const ValueKey('bubble-caption'));
    expect(caption, findsOneWidget);
    expect(find.textContaining('A long caption', findRichText: true),
        findsOneWidget);
    final photoBox = tester.getRect(find.byType(ClipRRect).first);
    final captionBox = tester.getRect(caption);
    expect(captionBox.top, greaterThanOrEqualTo(photoBox.bottom - 1));
    expect(captionBox.width, lessThanOrEqualTo(photoBox.width + 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('no caption: no caption line', (tester) async {
    await pump(tester, photo('IMG_1.jpg'));
    expect(find.byKey(const ValueKey('bubble-caption')), findsNothing);
  });
}
