import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

ChatMessage _voice({
  required String assetId,
  ChatUploadState state = ChatUploadState.uploading,
  Duration? duration = const Duration(seconds: 7),
}) => ChatMessage(
  localId: 'v1',
  conversationId: 'c1',
  senderId: 'me',
  senderName: 'Me',
  isMe: true,
  kind: ChatMessageKind.voice,
  attachment: ChatAttachment(
    assetId: assetId,
    fileName: 'voice.m4a',
    mimeType: 'audio/mp4',
    sizeBytes: 100,
    uploadState: state,
    duration: duration,
  ),
  status: ChatMessageStatus.pending,
  createdAt: DateTime(2026, 12, 9, 9),
);

void main() {
  group('voiceNoteDuration', () {
    test('uses the file length when it is plausible', () {
      expect(
        voiceNoteDuration(
          fromFile: const Duration(milliseconds: 7400),
          recorded: const Duration(milliseconds: 7350),
        ),
        const Duration(milliseconds: 7400),
      );
    });

    test('falls back to the recorded time when the file says 0 or nothing', () {
      const recorded = Duration(milliseconds: 6200);
      expect(voiceNoteDuration(fromFile: null, recorded: recorded), recorded);
      expect(
        voiceNoteDuration(fromFile: Duration.zero, recorded: recorded),
        recorded,
      );
      expect(
        voiceNoteDuration(
          fromFile: const Duration(milliseconds: 300),
          recorded: recorded,
        ),
        recorded,
      );
    });

    test('a header written mid-recording does not win', () {
      expect(
        voiceNoteDuration(
          fromFile: const Duration(seconds: 1),
          recorded: const Duration(seconds: 12),
        ),
        const Duration(seconds: 12),
      );
    });

    test('never shows under one second', () {
      expect(
        voiceNoteDuration(fromFile: null, recorded: Duration.zero),
        const Duration(seconds: 1),
      );
    });
  });

  group('a voice note still sending', () {
    Future<int> tapPlay(WidgetTester tester, ChatMessage m) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ConversationMessageBubble(
              message: m,
              isHighlighted: false,
              searchQuery: '',
              onRetry: () {},
              onPlayVoice: (_) => taps++,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byIcon(Icons.play_circle_fill));
      await tester.pump();
      return taps;
    }

    testWidgets('shows its length and plays from the phone', (tester) async {
      final m = _voice(assetId: 'local_file:/data/voice.m4a');
      expect(await tapPlay(tester, m), 1);
      expect(find.text('0:07'), findsOneWidget);
    });

    testWidgets('a note with no local copy waits for the upload', (
      tester,
    ) async {
      final m = _voice(assetId: '');
      expect(await tapPlay(tester, m), 0);
    });
  });
}
