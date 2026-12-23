import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/utils/open_file.dart';
import 'package:nexus/widgets/chat_theme.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/message_status_tick.dart';
import 'package:open_filex/open_filex.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

ChatMessage message({ChatAttachment? attachment}) => ChatMessage(
  localId: 'm1',
  clientLabel: 'local#1',
  conversationId: 'c1',
  senderId: 'me',
  senderName: 'Me',
  senderUsername: 'me',
  senderAvatar: '',
  isMe: true,
  kind: attachment == null ? ChatMessageKind.text : ChatMessageKind.voice,
  text: attachment == null ? 'hello' : '',
  status: ChatMessageStatus.read,
  createdAt: DateTime.now(),
  attachment: attachment,
);

void main() {
  Future<void> pump(WidgetTester tester, ChatMessage m, {int theme = 0}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationMessageBubble(
              message: m,
              isHighlighted: false,
              searchQuery: '',
              onRetry: () {},
              isGroup: true,
              themeColors: chatBubbleThemeColors(theme),
            ),
          ),
        ),
      );

  test('every bubble colour can be read, and shows its read tick', () {
    for (final (dark, behind) in [
      (false, const Color(0xFFF7F3F3)),
      (true, const Color(0xFF140E0F)),
    ]) {
      for (var i = 0; i < kChatThemes.length; i++) {
        final name = '${kChatThemes[i].name} ${dark ? 'dark' : 'light'}';
        // As the bubble draws them, a little see-through.
        final drawn = [
          for (final c in chatBubbleColors(i, dark: dark))
            Color.alphaBlend(
              c.withValues(alpha: i == 0 ? (dark ? .88 : .92) : .94),
              behind,
            ),
        ];
        for (final c in drawn) {
          expect(contrast(Colors.white, c), greaterThan(4.5), reason: name);
        }
        if (i == 0) continue; // the app's own colour, unchanged
        // The tick sits at the lower end, past the middle.
        final middle = Color.lerp(drawn.first, drawn.last, .5)!;
        expect(
          contrast(kReadTickOnTheme, middle),
          greaterThan(3),
          reason: name,
        );
      }
    }
  });

  testWidgets('the read tick is lighter on a chosen colour', (tester) async {
    Color? tick() =>
        tester.widget<Icon>(find.byKey(const ValueKey('bubble-tick'))).color;
    await pump(tester, message());
    expect(tick(), kReadTickOnMaroon);
    await pump(tester, message(), theme: 7);
    expect(tick(), kReadTickOnTheme);
  });

  testWidgets('a voice note of unknown length does not say 0:00', (
    tester,
  ) async {
    ChatAttachment voice(Duration? d) => ChatAttachment(
      assetId: 'a1',
      fileName: 'voice.m4a',
      mimeType: 'audio/mp4',
      sizeBytes: 9000,
      duration: d,
    );
    await pump(tester, message(attachment: voice(null)));
    expect(find.text('0:00'), findsNothing);
    expect(tester.takeException(), isNull);
    await pump(
      tester,
      message(attachment: voice(const Duration(seconds: 12))),
    );
    expect(find.text('0:12'), findsOneWidget);
  });

  test('a file that cannot be opened says why, not in the plugin\'s words',
      () async {
    addTearDown(() => fileOpener = OpenFilex.open);
    final l = currentL10n();
    for (final (type, says) in [
      (ResultType.done, null),
      (ResultType.noAppToOpen, l.noAppToOpenFile),
      (ResultType.fileNotFound, l.couldNotOpenTheFile),
      (ResultType.permissionDenied, l.couldNotOpenTheFile),
    ]) {
      fileOpener = (_) async => OpenResult(type: type, message: 'raw');
      expect(await openFileOrExplain('x.docx'), says);
    }
    fileOpener = (_) => throw Exception('raw');
    expect(await openFileOrExplain('x.docx'), l.couldNotOpenTheFile);
  });
}
