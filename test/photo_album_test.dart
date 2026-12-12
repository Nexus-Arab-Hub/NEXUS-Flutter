import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

final t0 = DateTime(2026, 12, 8, 21, 0);

ChatMessage photo(int i, {int seconds = 0, String sender = 'me', String? text}) =>
    ChatMessage(
      localId: 'p$i',
      clientLabel: 'p$i',
      conversationId: 'c1',
      senderId: sender,
      senderName: 'Me',
      senderUsername: 'me',
      senderAvatar: '',
      isMe: sender == 'me',
      kind: ChatMessageKind.attachment,
      isDeleted: false,
      text: text ?? 'IMG_$i.jpg',
      status: ChatMessageStatus.sent,
      seqId: i + 1,
      createdAt: t0.add(Duration(seconds: seconds)),
      attachment: ChatAttachment(
        assetId: 'a$i',
        fileName: 'IMG_$i.jpg',
        mimeType: 'image/jpeg',
        sizeBytes: 10,
        uploadState: ChatUploadState.uploaded,
      ),
    );

ChatMessage words(int i, {int seconds = 0}) => ChatMessage(
      localId: 't$i',
      clientLabel: 't$i',
      conversationId: 'c1',
      senderId: 'me',
      senderName: 'Me',
      senderUsername: 'me',
      senderAvatar: '',
      isMe: true,
      kind: ChatMessageKind.text,
      isDeleted: false,
      text: 'hi',
      status: ChatMessageStatus.sent,
      seqId: 100 + i,
      createdAt: t0.add(Duration(seconds: seconds)),
    );

void main() {
  group('photoAlbumRuns', () {
    test('4 or more photos in a row from one sender make an album', () {
      final list = [for (var i = 0; i < 5; i++) photo(i, seconds: i * 5)];
      expect(photoAlbumRuns(list), [
        [0, 1, 2, 3, 4],
      ]);
    });

    test('3 photos stay separate', () {
      expect(photoAlbumRuns([for (var i = 0; i < 3; i++) photo(i)]), isEmpty);
    });

    test('a text, another sender, a long gap or a caption breaks the run',
        () {
      final list = [
        for (var i = 0; i < 4; i++) photo(i, seconds: i),
        words(0, seconds: 10),
        for (var i = 4; i < 8; i++) photo(i, seconds: 20 + i),
        photo(8, seconds: 40, sender: 'other'),
        photo(9, seconds: 400),
        photo(10, seconds: 401, text: 'look at this'),
      ];
      expect(photoAlbumRuns(list), [
        [0, 1, 2, 3],
        [5, 6, 7, 8],
      ]);
    });

    test('the first unread starts a new run', () {
      final list = [for (var i = 0; i < 8; i++) photo(i, seconds: i)];
      expect(photoAlbumRuns(list, breakBefore: 'p4'), [
        [0, 1, 2, 3],
        [4, 5, 6, 7],
      ]);
    });
  });

  testWidgets('the album shows four tiles, "+N", and opens the tapped photo',
      (tester) async {
    final photos = [for (var i = 0; i < 6; i++) photo(i, seconds: i)];
    ChatMessage? opened;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConversationMessageBubble(
          message: photos.last,
          album: photos,
          albumImageBytes: List<Uint8List?>.filled(6, null),
          onOpenAlbumPhoto: (m) => opened = m,
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          onDeleteUnsent: () {},
        ),
      ),
    ));
    expect(find.byKey(const ValueKey('photo-album')), findsOneWidget);
    expect(find.byKey(const ValueKey('album-photo-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('album-photo-4')), findsNothing);
    expect(find.text('+2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('album-photo-1')));
    expect(opened?.localId, 'p1');
    expect(tester.takeException(), isNull);
  });
}
