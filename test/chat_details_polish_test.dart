import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/message_info_screen.dart';
import 'package:nexus/widgets/chat_preview_text.dart';
import 'package:nexus/widgets/conversation_composer.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

/// Small details of the chat: photo edges, reactions, one search field,
/// reading order, touch areas and names for screen readers.
void main() {
  Widget app(Widget child, {String locale = 'ar', NexusPalette? palette}) {
    final p = palette ?? NexusPalette.light;
    return MaterialApp(
      theme: NexusMaterialTheme.of(p),
      locale: Locale(locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: NexusScope(
        palette: p,
        child: Scaffold(body: Center(child: child)),
      ),
    );
  }

  ChatMessage message({
    bool isMe = true,
    ChatAttachment? attachment,
    String? text = 'hello',
    List<ChatReaction> reactions = const [],
  }) => ChatMessage(
    localId: 'm',
    conversationId: 'c',
    senderId: isMe ? 'me' : 'sara',
    senderName: isMe ? 'me' : 'Sara',
    isMe: isMe,
    kind: attachment == null
        ? ChatMessageKind.text
        : attachment.isVoice
        ? ChatMessageKind.voice
        : ChatMessageKind.attachment,
    text: text,
    attachment: attachment,
    reactions: reactions,
    status: ChatMessageStatus.sent,
    createdAt: DateTime.utc(2026, 12, 1, 12),
    seqId: 1,
  );

  Widget bubble(
    ChatMessage m, {
    ValueChanged<ChatMessage>? onSenderTap,
    ValueChanged<ChatMessage>? onPlayVoice,
    bool isGroup = false,
    double startInset = 0,
  }) => ConversationMessageBubble(
    message: m,
    isHighlighted: false,
    searchQuery: '',
    onRetry: () {},
    isGroup: isGroup,
    onSenderTap: onSenderTap,
    onPlayVoice: onPlayVoice,
    startInset: startInset,
  );

  final shape = find.byWidgetPredicate(
    (w) =>
        w is DecoratedBox &&
        w.decoration is ShapeDecoration &&
        (w.decoration as ShapeDecoration).shape is ChatBubbleShape,
  );

  testWidgets('a photo leaves no strip of the bubble under it', (tester) async {
    await tester.pumpWidget(
      app(
        bubble(
          message(
            text: null,
            attachment: const ChatAttachment(
              assetId: 'p',
              fileName: 'p.jpg',
              mimeType: 'image/jpeg',
              sizeBytes: 9,
              pixelWidth: 640,
              pixelHeight: 480,
            ),
          ),
        ),
        locale: 'en',
      ),
    );
    final photo = find
        .ancestor(
          of: find.text('Loading photo…'),
          matching: find.byType(ClipRRect),
        )
        .first;
    final outer = tester.getRect(shape);
    expect(tester.getRect(photo).top, outer.top);
    expect(tester.getRect(photo).bottom, outer.bottom);
  });

  testWidgets('a reaction overlaps the bubble but not its last line', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        bubble(
          message(
            reactions: [
              ChatReaction(
                userId: 'sara',
                emoji: '👍',
                createdAt: DateTime.utc(2026, 12, 1),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chip = tester.getRect(find.byKey(const ValueKey('message-reactions')));
    final text = tester.getRect(find.textContaining('hello', findRichText: true));
    expect(chip.top, lessThan(tester.getRect(shape).bottom));
    expect(chip.top, greaterThanOrEqualTo(text.bottom));
  });

  testWidgets('sender and message are one text in the message\'s direction', (
    tester,
  ) async {
    Future<Text> line(String sender, String raw, String locale) async {
      await tester.pumpWidget(
        app(
          ChatPreviewText(
            raw,
            sender: sender,
            textKey: const ValueKey('line'),
            style: const TextStyle(fontSize: 14),
          ),
          locale: locale,
        ),
      );
      return tester.widget<Text>(find.byKey(const ValueKey('line')));
    }

    var t = await line('سارة', 'الملخص اتحدث', 'en');
    expect(t.textSpan!.toPlainText(), 'سارة: الملخص اتحدث');
    expect(t.textDirection, TextDirection.rtl);
    expect(t.textAlign, TextAlign.left, reason: 'lined up with other rows');

    t = await line('Sara', 'Done', 'ar');
    expect(t.textSpan!.toPlainText(), 'Sara: Done');
    expect(t.textDirection, TextDirection.ltr);
    expect(t.textAlign, TextAlign.right);

    // A name in the other direction keeps its colon beside it.
    t = await line('سارة', '📷 Photo', 'en');
    expect(t.textDirection, TextDirection.ltr);
    expect(t.textSpan!.toPlainText(), startsWith('\u2068سارة\u2069: '));
    expect(find.byIcon(Icons.photo_camera_outlined), findsOneWidget);
  });

  testWidgets('the sender photo has a 48 wide touch area beside the bubble', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      app(
        bubble(
          message(isMe: false),
          isGroup: true,
          startInset: 14,
          onSenderTap: (_) => taps++,
        ),
        locale: 'en',
      ),
    );
    final area = tester.getRect(
      find.byKey(const ValueKey('message-sender-avatar')),
    );
    expect(area.width, greaterThanOrEqualTo(48));
    expect(area.height, greaterThanOrEqualTo(48));
    expect(area.right, lessThanOrEqualTo(tester.getRect(shape).left));
    await tester.tapAt(area.topLeft + const Offset(2, 2));
    expect(taps, 1);
  });

  testWidgets('every filter can be tapped on its full 52 height', (
    tester,
  ) async {
    var picked = -1;
    await tester.pumpWidget(
      app(
        NexusSegmentedTabs(
          labels: const ['A', 'B'],
          selected: 0,
          onChanged: (i) => picked = i,
        ),
        locale: 'en',
      ),
    );
    final tabs = tester.getRect(find.byType(NexusSegmentedTabs));
    expect(tabs.height, 52);
    await tester.tapAt(Offset(tabs.right - 40, tabs.top + 1));
    expect(picked, 1);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('segmented-tabs-indicator')))
          .height,
      44,
    );
  });

  testWidgets('the mic is one button with a name', (tester) async {
    final handle = tester.ensureSemantics();
    var started = 0;
    await tester.pumpWidget(
      app(
        ConversationComposer(
          controller: TextEditingController(),
          isRecording: false,
          pendingOfflineCount: 0,
          replyingTo: null,
          onRetryAll: () {},
          onSendText: () {},
          onCancelReply: () {},
          onAttachmentPressed: () {},
          onStartVoiceRecording: () async => started++,
        ),
        locale: 'en',
      ),
    );
    final buttons = <SemanticsNode>[];
    void visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (data.flagsCollection.isButton) buttons.add(node);
      node.visitChildren((c) {
        visit(c);
        return true;
      });
    }

    var root = tester.getSemantics(find.byType(ConversationComposer));
    while (root.parent != null) {
      root = root.parent!;
    }
    visit(root);
    final names = {
      for (final b in buttons)
        b.id: '${b.getSemanticsData().label}${b.getSemanticsData().tooltip}',
    };
    expect(names.values, everyElement(isNotEmpty));
    final mic = find.bySemanticsLabel(RegExp('^Record voice message'));
    expect(mic, findsOneWidget);
    final node = tester.getSemantics(mic);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pump();
    expect(started, 1);
    handle.dispose();
  });

  testWidgets('message info: the chat info header, and a voice note plays', (
    tester,
  ) async {
    final played = <String>[];
    final voice = message(
      text: null,
      attachment: const ChatAttachment(
        assetId: 'v',
        fileName: 'v.m4a',
        mimeType: 'audio/mp4',
        sizeBytes: 9,
        duration: Duration(seconds: 4),
      ),
    );
    Future<void> open({required bool plays}) async {
      await tester.pumpWidget(
        app(
          MessageInfoScreen(
            key: ValueKey(plays),
            message: voice,
            isGroup: false,
            members: const [],
            loadReceipts: () async => const {},
            previewPlays: plays,
            preview: bubble(voice, onPlayVoice: (m) => played.add(m.localId)),
          ),
          locale: 'en',
        ),
      );
      await tester.pumpAndSettle();
    }

    await open(plays: true);
    expect(find.byType(NexusTopRow), findsOneWidget);
    expect(find.byType(NexusBackButton), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    await tester.tap(find.byIcon(Icons.play_circle_fill));
    expect(played, ['m']);

    await open(plays: false);
    await tester.tap(find.byIcon(Icons.play_circle_fill), warnIfMissed: false);
    expect(played, ['m'], reason: 'other previews only show the message');
  });

  test('the Arabic app speaks one tone', () {
    final ar = lookupAppLocalizations(const Locale('ar'));
    final colloquial = RegExp(
      '(^|[^\u0621-\u064a])(مش|مفيش|عشان|لسه|دلوقتي|معرفناش|امبارح|اللي|حد)'
      r'($|[^ء-ي])',
    );
    for (final text in [
      ar.holdToRecord,
      ar.editOffline,
      ar.messageInfoWaiting,
      ar.messageInfoReceiptsOff,
      ar.messageInfoPeerMayHide('سارة'),
      ar.messageInfoTimeUnknown,
      ar.noUserMatches('سارة'),
      ar.subNotYetHint,
      ar.someoneIsTyping,
      ar.couldNotSaveMedia,
      ar.messageInfoYesterday,
    ]) {
      expect(text, isNot(matches(colloquial)));
    }
  });
}
