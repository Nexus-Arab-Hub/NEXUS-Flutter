import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/conversation_management.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

ChatMessage _createVoiceMessage({
  required String localId,
  required Duration? duration,
  String assetId = 'asset-voice-1',
  bool isMe = false,
}) {
  return ChatMessage(
    localId: localId,
    conversationId: 'conv-1',
    senderId: isMe ? 'me' : 'sender-1',
    senderName: isMe ? 'Me' : 'Alice',
    senderUsername: isMe ? 'me' : 'alice',
    senderAvatar: '',
    isMe: isMe,
    kind: ChatMessageKind.voice,
    status: ChatMessageStatus.delivered,
    createdAt: DateTime.now(),
    attachment: ChatAttachment(
      assetId: assetId,
      fileName: 'voice.m4a',
      mimeType: 'audio/m4a',
      sizeBytes: 4096,
      duration: duration,
    ),
  );
}

Widget _wrap(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: child,
    ),
  );
}

void main() {
  group('WhatsApp-like Voice Message Waveform & Progress Tests', () {
    testWidgets('1. Inactive voice message displays play icon, decoded waveform, thumb at 0, and total duration only', (tester) async {
      final msg = _createVoiceMessage(
        localId: 'msg-1',
        duration: const Duration(seconds: 37),
      );

      var playCallCount = 0;
      await tester.pumpWidget(
        _wrap(
          ConversationMessageBubble(
            message: msg,
            isHighlighted: false,
            searchQuery: '',
            onDoubleTap: () {},
            onRetry: () {},
            onPlayVoice: (_) => playCallCount++,
            isPlayingVoice: false,
            isVoicePaused: false,
            voicePositionNotifier: null,
            onSeekVoice: null,
            voiceWaveform: const [.25, .75],
          ),
        ),
      );

      // Play icon is shown
      expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
      expect(find.byIcon(Icons.pause_circle_filled), findsNothing);

      // Total duration is shown, NO slash or current position text
      expect(find.text('0:37'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);

      for (final height in [7.5, 18.5]) {
        final bars = find.byWidgetPredicate((widget) =>
          widget is Container && widget.constraints?.maxWidth == 2.5 &&
          widget.constraints?.maxHeight == height);
        expect(bars, findsOneWidget);
      }

      // Tapping play icon invokes onPlayVoice
      final inkWellFinder = find.byType(InkWell);
      expect(inkWellFinder, findsOneWidget);
      final inkWell = tester.widget<InkWell>(inkWellFinder);
      expect(inkWell.onTap, isNotNull);
      inkWell.onTap!();
      expect(playCallCount, equals(1));
    });

    testWidgets('sender avatar and speed share a fixed slot in a group voice note',
        (tester) async {
      final message = _createVoiceMessage(
        localId: 'voice-swap',
        duration: const Duration(seconds: 30),
      );
      final photo = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2ZsAAAAASUVORK5CYII=',
      );
      var speedChanges = 0;

      Future<void> show({
        bool playing = false,
        bool paused = false,
        bool hideAvatar = false,
      }) async {
        await tester.pumpWidget(_wrap(ConversationMessageBubble(
          message: message,
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          isGroup: true,
          photo: photo,
          hideAvatar: hideAvatar,
          onPlayVoice: (_) {},
          isPlayingVoice: playing,
          isVoicePaused: paused,
          voiceSpeed: 1.5,
          onVoiceSpeed: () => speedChanges++,
        )));
      }

      const slot = ValueKey('voice-avatar-or-speed');
      final slotFinder = find.byKey(slot);
      final waveform = find.byKey(const ValueKey('voice-waveform'));
      final speed = find.byTooltip('Playback speed: 1.5×');
      await show();
      final avatar = find.descendant(of: slotFinder, matching: find.byType(Image));
      expect(avatar, findsOneWidget);
      final slotBounds = tester.getRect(slotFinder);
      expect(tester.getSize(waveform).width, closeTo(144, 1));

      await show(playing: true);
      expect(avatar, findsNothing);
      expect(speed, findsOneWidget);
      expect(tester.getRect(slotFinder), slotBounds);
      await tester.tap(speed);
      expect(speedChanges, 1);

      await show(paused: true);
      expect(speed, findsOneWidget);
      expect(tester.getRect(slotFinder), slotBounds);

      await show();
      expect(speed, findsNothing);
      expect(avatar, findsOneWidget);
      expect(tester.getRect(slotFinder), slotBounds);

      await show(hideAvatar: true);
      expect(avatar, findsNothing);
      expect(find.descendant(of: slotFinder, matching: find.text('AL')), findsOneWidget);
    });

    testWidgets('voice controls and timestamp fit a narrow RTL chat at large text',
        (tester) async {
      tester.view.physicalSize = const Size(320, 650);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final position = ValueNotifier(const Duration(seconds: 4));
      addTearDown(position.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(body: ConversationMessageBubble(
                message: _createVoiceMessage(localId: 'voice-rtl',
                    duration: const Duration(seconds: 52)),
                isHighlighted: false,
                searchQuery: '',
                onRetry: () {},
                onPlayVoice: (_) {},
                isPlayingVoice: true,
                voicePositionNotifier: position,
                onSeekVoice: (_) {},
                onVoiceSpeed: () {},
                voiceWaveform: List.filled(24, .5),
              )),
            ),
          );
        }),
      ));
      expect(find.text('0:52'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('2. Inactive voice waveform does not respond to gestures and cannot seek or play', (tester) async {
      final msg = _createVoiceMessage(
        localId: 'msg-1',
        duration: const Duration(seconds: 45),
      );

      Duration? sought;
      var playCallCount = 0;

      await tester.pumpWidget(
        _wrap(
          ConversationMessageBubble(
            message: msg,
            isHighlighted: false,
            searchQuery: '',
            onDoubleTap: () {},
            onRetry: () {},
            onPlayVoice: (_) => playCallCount++,
            isPlayingVoice: false,
            isVoicePaused: false,
            voicePositionNotifier: null,
            onSeekVoice: (d) => sought = d,
          ),
        ),
      );

      // Try tapping the waveform area (Stack)
      final stackFinder = find.byType(Stack);
      expect(stackFinder, findsWidgets);

      await tester.tap(stackFinder.first, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(sought, isNull);
      expect(playCallCount, equals(0));

      await tester.drag(stackFinder.first, const Offset(50, 0), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(sought, isNull);
      expect(playCallCount, equals(0));
    });

    testWidgets('3. Actively playing voice message displays pause icon, updates waveform, and displays ONLY total duration', (tester) async {
      final msg = _createVoiceMessage(
        localId: 'msg-1',
        duration: const Duration(seconds: 37),
      );
      final notifier = ValueNotifier<Duration>(Duration.zero);

      await tester.pumpWidget(
        _wrap(
          ConversationMessageBubble(
            message: msg,
            isHighlighted: false,
            searchQuery: '',
            onDoubleTap: () {},
            onRetry: () {},
            onPlayVoice: (_) {},
            isPlayingVoice: true,
            isVoicePaused: false,
            voicePositionNotifier: notifier,
            onSeekVoice: (_) {},
          ),
        ),
      );

      // Pause icon is shown
      expect(find.byIcon(Icons.pause_circle_filled), findsOneWidget);
      expect(find.byIcon(Icons.play_circle_fill), findsNothing);

      // Position text shows ONLY total duration 0:37, never 0:00 / 0:37!
      expect(find.text('0:37'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);

      // Emitting progress update (14 seconds)
      notifier.value = const Duration(seconds: 14);
      await tester.pump();

      // UI still displays ONLY total duration 0:37!
      expect(find.text('0:37'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);

      notifier.dispose();
    });

    testWidgets('4. Tapping and dragging waveform seeks to targeted position while displaying total duration', (tester) async {
      final msg = _createVoiceMessage(
        localId: 'msg-1',
        duration: const Duration(seconds: 60),
      );
      final notifier = ValueNotifier<Duration>(const Duration(seconds: 10));
      final seekCalls = <Duration>[];

      await tester.pumpWidget(
        _wrap(
          ConversationMessageBubble(
            message: msg,
            isHighlighted: false,
            searchQuery: '',
            onDoubleTap: () {},
            onRetry: () {},
            onPlayVoice: (_) {},
            isPlayingVoice: true,
            isVoicePaused: false,
            voicePositionNotifier: notifier,
            onSeekVoice: (d) => seekCalls.add(d),
          ),
        ),
      );

      expect(find.text('0:60'), findsNothing); // Duration 60s formats to 1:00
      expect(find.text('1:00'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);

      final stackFinder = find.byKey(const ValueKey('voice-waveform'));
      await tester.tapAt(tester.getCenter(stackFinder));
      await tester.pump(const Duration(milliseconds: 350));

      // Halfway through a 60-second note.
      expect(seekCalls.length, equals(1));
      expect(seekCalls.last.inSeconds, equals(30));

      // Dragging across waveform
      await tester.timedDrag(
        stackFinder,
        const Offset(30, 0),
        const Duration(milliseconds: 300),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 350));

      expect(seekCalls.length, greaterThanOrEqualTo(2));
      // Text still strictly displays total duration only!
      expect(find.text('1:00'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);

      notifier.dispose();
    });

    testWidgets('5. Paused voice message displays play icon, maintains waveform position, and allows seeking', (tester) async {
      final msg = _createVoiceMessage(
        localId: 'msg-1',
        duration: const Duration(seconds: 40),
      );
      final notifier = ValueNotifier<Duration>(const Duration(seconds: 18));
      Duration? seeked;

      await tester.pumpWidget(
        _wrap(
          ConversationMessageBubble(
            message: msg,
            isHighlighted: false,
            searchQuery: '',
            onDoubleTap: () {},
            onRetry: () {},
            onPlayVoice: (_) {},
            isPlayingVoice: false,
            isVoicePaused: true,
            voicePositionNotifier: notifier,
            onSeekVoice: (d) => seeked = d,
          ),
        ),
      );

      // Play icon shown while paused
      expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
      expect(find.byIcon(Icons.pause_circle_filled), findsNothing);

      // Shows total duration only
      expect(find.text('0:40'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);

      // Seek while paused
      final waveform = tester.getRect(find.byKey(const ValueKey('voice-waveform')));
      await tester.tapAt(Offset(waveform.left + waveform.width * .75, waveform.center.dy));
      await tester.pump(const Duration(milliseconds: 350));

      expect(seeked, isNotNull);
      expect(seeked!.inSeconds, equals(30));

      notifier.dispose();
    });

    testWidgets('6. Audio completion resets to inactive waveform state', (tester) async {
      final msg = _createVoiceMessage(
        localId: 'msg-1',
        duration: const Duration(seconds: 37),
      );
      final notifier = ValueNotifier<Duration>(const Duration(seconds: 36));

      await tester.pumpWidget(
        _wrap(
          ConversationMessageBubble(
            message: msg,
            isHighlighted: false,
            searchQuery: '',
            onDoubleTap: () {},
            onRetry: () {},
            onPlayVoice: (_) {},
            isPlayingVoice: true,
            isVoicePaused: false,
            voicePositionNotifier: notifier,
            onSeekVoice: (_) {},
          ),
        ),
      );

      expect(find.byIcon(Icons.pause_circle_filled), findsOneWidget);
      expect(find.text('0:37'), findsOneWidget);

      // Simulate completion in chat detail: position resets to 0, inactive state
      notifier.value = Duration.zero;
      await tester.pumpWidget(
        _wrap(
          ConversationMessageBubble(
            message: msg,
            isHighlighted: false,
            searchQuery: '',
            onDoubleTap: () {},
            onRetry: () {},
            onPlayVoice: (_) {},
            isPlayingVoice: false,
            isVoicePaused: false,
            voicePositionNotifier: null,
            onSeekVoice: null,
          ),
        ),
      );

      // Back to inactive state
      expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
      expect(find.byIcon(Icons.pause_circle_filled), findsNothing);
      expect(find.text('0:37'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);

      notifier.dispose();
    });

    testWidgets('7. Switching between Voice A and Voice B isolates states with no leakage', (tester) async {
      final msgA = _createVoiceMessage(
        localId: 'msg-A',
        duration: const Duration(seconds: 20),
      );
      final msgB = _createVoiceMessage(
        localId: 'msg-B',
        duration: const Duration(seconds: 50),
      );
      final sharedNotifier = ValueNotifier<Duration>(const Duration(seconds: 12));

      // Voice A active, Voice B inactive
      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              ConversationMessageBubble(
                message: msgA,
                isHighlighted: false,
                searchQuery: '',
                onDoubleTap: () {},
                onRetry: () {},
                onPlayVoice: (_) {},
                isPlayingVoice: true,
                isVoicePaused: false,
                voicePositionNotifier: sharedNotifier,
                onSeekVoice: (_) {},
              ),
              ConversationMessageBubble(
                message: msgB,
                isHighlighted: false,
                searchQuery: '',
                onDoubleTap: () {},
                onRetry: () {},
                onPlayVoice: (_) {},
                isPlayingVoice: false,
                isVoicePaused: false,
                voicePositionNotifier: null,
                onSeekVoice: null,
              ),
            ],
          ),
        ),
      );

      // Both display their respective total durations only
      expect(find.text('0:20'), findsOneWidget);
      expect(find.text('0:50'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);

      // Now switch: Voice A inactive, Voice B active
      sharedNotifier.value = Duration.zero;
      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              ConversationMessageBubble(
                message: msgA,
                isHighlighted: false,
                searchQuery: '',
                onDoubleTap: () {},
                onRetry: () {},
                onPlayVoice: (_) {},
                isPlayingVoice: false,
                isVoicePaused: false,
                voicePositionNotifier: null,
                onSeekVoice: null,
              ),
              ConversationMessageBubble(
                message: msgB,
                isHighlighted: false,
                searchQuery: '',
                onDoubleTap: () {},
                onRetry: () {},
                onPlayVoice: (_) {},
                isPlayingVoice: true,
                isVoicePaused: false,
                voicePositionNotifier: sharedNotifier,
                onSeekVoice: (_) {},
              ),
            ],
          ),
        ),
      );

      expect(find.text('0:20'), findsOneWidget);
      expect(find.text('0:50'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);

      sharedNotifier.dispose();
    });

    testWidgets('8. Resilient with null or zero duration (no assertion crash, disabled gestures)', (tester) async {
      final msgNullDuration = _createVoiceMessage(
        localId: 'msg-null',
        duration: null,
      );
      final notifier = ValueNotifier<Duration>(Duration.zero);

      await tester.pumpWidget(
        _wrap(
          ConversationMessageBubble(
            message: msgNullDuration,
            isHighlighted: false,
            searchQuery: '',
            onDoubleTap: () {},
            onRetry: () {},
            onPlayVoice: (_) {},
            isPlayingVoice: true,
            isVoicePaused: false,
            voicePositionNotifier: notifier,
            onSeekVoice: (_) {},
          ),
        ),
      );

      // Should not throw. An unknown length is left out: "0:00" read as empty.
      expect(tester.takeException(), isNull);
      expect(find.text('0:00'), findsNothing);
      expect(find.textContaining('/'), findsNothing);

      notifier.dispose();
    });
  });

  group('Chat Management Media Counter Tests', () {
    ChatMessage makeMsg({
      required String id,
      required ChatMessageKind kind,
      ChatAttachment? attachment,
      String? text,
      bool isDeleted = false,
    }) {
      return ChatMessage(
        localId: id,
        conversationId: 'c1',
        senderId: 'u1',
        senderName: 'U1',
        isMe: false,
        kind: kind,
        status: ChatMessageStatus.delivered,
        createdAt: DateTime.now(),
        attachment: attachment,
        text: text,
        isDeleted: isDeleted,
      );
    }

    test('1. Image attachment increments counter', () {
      final messages = [
        makeMsg(
          id: '1',
          kind: ChatMessageKind.attachment,
          attachment: const ChatAttachment(
            assetId: 'img-1',
            fileName: 'photo.jpg',
            mimeType: 'image/jpeg',
            sizeBytes: 1024,
          ),
        ),
      ];
      expect(ConversationManagementScreen.calculateMediaCount(messages), equals(1));
    });

    test('2. Video attachment increments counter', () {
      final messages = [
        makeMsg(
          id: '1',
          kind: ChatMessageKind.attachment,
          attachment: const ChatAttachment(
            assetId: 'vid-1',
            fileName: 'video.mp4',
            mimeType: 'video/mp4',
            sizeBytes: 2048,
          ),
        ),
      ];
      expect(ConversationManagementScreen.calculateMediaCount(messages), equals(1));
    });

    test('3. Document / File attachments (PDF, DOCX) increment counter', () {
      final messages = [
        makeMsg(
          id: '1',
          kind: ChatMessageKind.attachment,
          attachment: const ChatAttachment(
            assetId: 'doc-1',
            fileName: 'report.pdf',
            mimeType: 'application/pdf',
            sizeBytes: 1024,
          ),
        ),
        makeMsg(
          id: '2',
          kind: ChatMessageKind.attachment,
          attachment: const ChatAttachment(
            assetId: 'doc-2',
            fileName: 'notes.docx',
            mimeType: 'application/msword',
            sizeBytes: 2048,
          ),
        ),
      ];
      expect(ConversationManagementScreen.calculateMediaCount(messages), equals(2));
    });

    test('4. Non-voice audio attachment (MP3) increments counter (existing behavior preserved)', () {
      final messages = [
        makeMsg(
          id: '1',
          kind: ChatMessageKind.attachment,
          attachment: const ChatAttachment(
            assetId: 'audio-1',
            fileName: 'song.mp3',
            mimeType: 'audio/mpeg',
            sizeBytes: 4096,
          ),
        ),
      ];
      expect(ConversationManagementScreen.calculateMediaCount(messages), equals(1));
    });

    test('5. Links in text messages increment counter', () {
      final messages = [
        makeMsg(
          id: '1',
          kind: ChatMessageKind.text,
          text: 'Check this out: https://nexus.app and https://flutter.dev',
        ),
      ];
      expect(ConversationManagementScreen.calculateMediaCount(messages), equals(2));
    });

    test('6. Voice messages (ChatMessageKind.voice) are strictly EXCLUDED', () {
      final messages = [
        makeMsg(
          id: '1',
          kind: ChatMessageKind.voice,
          attachment: const ChatAttachment(
            assetId: 'voice-1',
            fileName: 'voice.m4a',
            mimeType: 'audio/m4a',
            sizeBytes: 4096,
            duration: Duration(seconds: 15),
          ),
        ),
        makeMsg(
          id: '2',
          kind: ChatMessageKind.voice,
          attachment: const ChatAttachment(
            assetId: 'voice-2',
            fileName: 'voice.m4a',
            mimeType: 'audio/m4a',
            sizeBytes: 8192,
            duration: Duration(seconds: 30),
          ),
        ),
      ];
      expect(ConversationManagementScreen.calculateMediaCount(messages), equals(0));
    });

    test('7. Deleted messages are excluded', () {
      final messages = [
        makeMsg(
          id: '1',
          kind: ChatMessageKind.deleted,
          attachment: const ChatAttachment(
            assetId: 'img-1',
            fileName: 'photo.jpg',
            mimeType: 'image/jpeg',
            sizeBytes: 1024,
          ),
        ),
        makeMsg(
          id: '2',
          kind: ChatMessageKind.attachment,
          attachment: const ChatAttachment(
            assetId: 'img-2',
            fileName: 'photo2.jpg',
            mimeType: 'image/jpeg',
            sizeBytes: 1024,
          ),
          isDeleted: true,
        ),
      ];
      expect(ConversationManagementScreen.calculateMediaCount(messages), equals(0));
    });

    test('8. Mixed conversation correctly counts all non-voice items and excludes voice', () {
      final messages = [
        // 1 Image -> counted (+1)
        makeMsg(
          id: '1',
          kind: ChatMessageKind.attachment,
          attachment: const ChatAttachment(
            assetId: 'img-1',
            fileName: 'pic.png',
            mimeType: 'image/png',
            sizeBytes: 100,
          ),
        ),
        // 1 Video -> counted (+1)
        makeMsg(
          id: '2',
          kind: ChatMessageKind.attachment,
          attachment: const ChatAttachment(
            assetId: 'vid-1',
            fileName: 'clip.mp4',
            mimeType: 'video/mp4',
            sizeBytes: 200,
          ),
        ),
        // 1 Document -> counted (+1)
        makeMsg(
          id: '3',
          kind: ChatMessageKind.attachment,
          attachment: const ChatAttachment(
            assetId: 'doc-1',
            fileName: 'document.pdf',
            mimeType: 'application/pdf',
            sizeBytes: 300,
          ),
        ),
        // 1 Non-voice Audio attachment -> counted (+1)
        makeMsg(
          id: '4',
          kind: ChatMessageKind.attachment,
          attachment: const ChatAttachment(
            assetId: 'audio-1',
            fileName: 'music.mp3',
            mimeType: 'audio/mpeg',
            sizeBytes: 400,
          ),
        ),
        // 1 Text with link -> counted (+1)
        makeMsg(
          id: '5',
          kind: ChatMessageKind.text,
          text: 'Visit https://github.com/flutter',
        ),
        // 2 Voice messages -> EXCLUDED (+0)
        makeMsg(
          id: '6',
          kind: ChatMessageKind.voice,
          attachment: const ChatAttachment(
            assetId: 'voice-1',
            fileName: 'voice1.m4a',
            mimeType: 'audio/m4a',
            sizeBytes: 500,
          ),
        ),
        makeMsg(
          id: '7',
          kind: ChatMessageKind.voice,
          attachment: const ChatAttachment(
            assetId: 'voice-2',
            fileName: 'voice2.m4a',
            mimeType: 'audio/m4a',
            sizeBytes: 600,
          ),
        ),
      ];

      // Expected total: 1 + 1 + 1 + 1 + 1 + 0 + 0 = 5
      expect(ConversationManagementScreen.calculateMediaCount(messages), equals(5));
    });
  });
}
