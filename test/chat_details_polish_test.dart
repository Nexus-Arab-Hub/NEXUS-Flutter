import 'dart:convert';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/message_info_screen.dart';
import 'package:nexus/utils/text_direction.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:nexus/widgets/chat_preview_text.dart';
import 'package:nexus/widgets/chat_theme.dart';
import 'package:nexus/widgets/conversation_composer.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    ValueChanged<ChatMessage>? onReactionsTap,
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
    onReactionsTap: onReactionsTap,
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
    // Nor a lone tail of the bubble's colour beside it.
    final decoration =
        tester.widget<DecoratedBox>(shape).decoration as ShapeDecoration;
    expect((decoration.shape as ChatBubbleShape).tail, isFalse);
  });

  testWidgets('a reaction overlaps the bubble but not its last line', (
    tester,
  ) async {
    var opened = 0;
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
          onReactionsTap: (_) => opened++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chip = tester.getRect(find.byKey(const ValueKey('message-reactions')));
    final text = tester.getRect(find.textContaining('hello', findRichText: true));
    expect(chip.top, lessThan(tester.getRect(shape).bottom));
    expect(chip.top, greaterThanOrEqualTo(text.bottom));
    // A finger a little above or below it still opens it: 48 in all.
    final x = chip.center.dx;
    for (final y in [chip.bottom + 4, chip.bottom - 42, chip.center.dy]) {
      await tester.tapAt(Offset(x, y));
      await tester.pumpAndSettle();
    }
    expect(opened, 3);
    await tester.tapAt(Offset(x, chip.bottom - 50));
    await tester.pumpAndSettle();
    expect(opened, 3);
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

  testWidgets('the time is lighter than the message', (tester) async {
    await tester.pumpWidget(app(bubble(message()), locale: 'en'));
    final time = tester.widget<Text>(find.textContaining(RegExp(r'\d:\d\d')));
    expect(time.style!.fontWeight, FontWeight.w400);
  });

  testWidgets('not sent: the two buttons stay together', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (width, scale) in [(360.0, 1.0), (320.0, 1.0), (320.0, 1.3)]) {
      tester.view.physicalSize = Size(width, 740);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpWidget(
        app(
          ConversationMessageBubble(
            message: ChatMessage(
              localId: 'm',
              conversationId: 'c',
              senderId: 'me',
              isMe: true,
              kind: ChatMessageKind.text,
              text: 'hello',
              senderName: 'me',
              status: ChatMessageStatus.failed,
              createdAt: DateTime.utc(2026, 12, 1, 12),
            ),
            isHighlighted: false,
            searchQuery: '',
            onRetry: () {},
            onDeleteUnsent: () {},
          ),
          locale: 'en',
        ),
      );
      expect(tester.takeException(), isNull);
      final retry = tester.getCenter(find.text('Retry'));
      final delete = tester.getCenter(find.text('Delete'));
      expect(retry.dy, delete.dy, reason: '$width x$scale');
      expect(tester.getRect(find.text('Delete')).right, lessThan(width));
    }
  });

  group('names', () {
    test('a number stays with its extension in an Arabic file name', () {
      const mark = '\u200E';
      expect(fileNameForDisplay('محاضرة 3.pdf'), 'محاضرة 3$mark.pdf');
      expect(fileNameForDisplay('محاضرة.pdf'), 'محاضرة.pdf');
      expect(fileNameForDisplay('Lecture 3.pdf'), 'Lecture 3.pdf');
      expect(fileNameForDisplay('محاضرة 3.5'), 'محاضرة 3$mark.5');
      expect(
        fileNameForDisplay('محاضرة (2).docx'),
        'محاضرة \u2066(2).docx\u2069',
      );
      expect(fileNameForDisplay('Lecture (2).docx'), 'Lecture (2).docx');
      expect(fileNameForDisplay('محاضرة (نهائي).pdf'), 'محاضرة (نهائي).pdf');
    });

    testWidgets('a second download is drawn as "(2).docx"', (tester) async {
      for (final locale in ['ar', 'en']) {
        final shown = fileNameForDisplay('درس (2).docx');
        await tester.pumpWidget(app(ContentText(shown), locale: locale));
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(shown),
            matching: find.byType(RichText),
          ),
        );
        double left(String part) {
          final at = shown.indexOf(part);
          return text
              .getBoxesForSelection(
                TextSelection(baseOffset: at, extentOffset: at + part.length),
              )
              .first
              .left;
        }

        final order = [for (final s in ['(', '2', ')', '.', 'docx', 'درس']) left(s)];
        expect(order, [...order]..sort(), reason: locale);
      }
    });

    testWidgets('a long file name keeps its end, in a bubble with a reply', (
      tester,
    ) async {
      const name = 'ملخص المحاضرة النهائي النسخة الأخيرة جدا (2).docx';
      for (final locale in ['ar', 'en']) {
        await tester.pumpWidget(
          app(
            bubble(
              message(
                isMe: false,
                text: null,
                attachment: const ChatAttachment(
                  assetId: 'd',
                  fileName: name,
                  mimeType: 'application/msword',
                  sizeBytes: 2411724,
                ),
              ),
            ),
            locale: locale,
          ),
        );
        expect(tester.takeException(), isNull);
        final shown = tester.widget<Text>(find.textContaining('(2).docx'));
        expect(shown.data, startsWith('ملخص'));
        expect(shown.data, contains('…'));
        expect(shown.semanticsLabel, name);
        final drawn = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.textContaining('(2).docx'),
            matching: find.byType(RichText),
          ),
        );
        expect(drawn.didExceedMaxLines, isFalse, reason: 'cut only once');
        expect(find.textContaining('2.3 MB'), findsOneWidget);

        // The size reads the same way in both languages.
        await tester.pumpWidget(
          app(
            Builder(
              builder: (context) =>
                  Text('ملف • ${sizeForDisplay(context, '2.3 MB')}'),
            ),
            locale: locale,
          ),
        );
        final size = find.textContaining('2.3 MB');
        final line = tester.widget<Text>(size).data!;
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: size, matching: find.byType(RichText)),
        );
        double left(String part) => paragraph
            .getBoxesForSelection(
              TextSelection(
                baseOffset: line.indexOf(part),
                extentOffset: line.indexOf(part) + part.length,
              ),
            )
            .first
            .left;
        expect(left('2.3'), lessThan(left('MB')), reason: locale);
      }
    });

    testWidgets('file names: whole when they fit, any shape is safe', (
      tester,
    ) async {
      Future<String> shown(String name, double width) async {
        await tester.pumpWidget(
          app(SizedBox(width: width, child: FileNameText(name))),
        );
        expect(tester.takeException(), isNull);
        return tester.widget<Text>(find.byType(Text)).data!;
      }

      expect(await shown('a.pdf', 300), 'a.pdf');
      final long = await shown('${'lecture notes ' * 6}final.pdf', 300);
      expect(long, startsWith('lect'));
      expect(long, endsWith('…final.pdf'));
      for (final odd in ['', '.', 'x' * 90, '😀' * 40, 'a.${'b' * 60}']) {
        await shown(odd, 120);
      }
      // No room for start and end: the usual cut.
      expect(await shown('lecture notes final.pdf', 20), contains('notes'));
    });

    testWidgets('chat list: the streak shows only beside a whole name', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      ChatStreakStore.update('c1', [
        DateTime.now(),
        DateTime.now().subtract(const Duration(days: 1)),
      ]);
      Future<void> row(double scale) => tester.pumpWidget(
        app(
          MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 700),
              textScaler: TextScaler.linear(scale),
            ),
            child: SizedBox(
              width: 320,
              child: ChatListItem(
                chat: ChatConversation(
                  id: 'c1',
                  name: 'مشروع',
                  avatarUrl: '',
                  lastMessage: 'تمام',
                  timestamp: DateTime(2026, 12, 1),
                  unreadCount: 0,
                  isOnline: false,
                  type: ChatType.direct,
                ),
                onTap: () {},
              ),
            ),
          ),
        ),
      );
      final streak = find.textContaining('🔥');
      await row(1);
      expect(streak, findsOneWidget);
      await row(2.4);
      expect(streak, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a file is drawn in reading order, in both languages', (
      tester,
    ) async {
      for (final locale in ['ar', 'en']) {
        await tester.pumpWidget(
          app(
            bubble(
              message(
                isMe: false,
                text: null,
                attachment: const ChatAttachment(
                  assetId: 'd',
                  fileName: 'درس 3.pdf',
                  mimeType: 'application/pdf',
                  sizeBytes: 9000,
                ),
              ),
            ),
            locale: locale,
          ),
        );
        final shown = fileNameForDisplay('درس 3.pdf');
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(shown),
            matching: find.byType(RichText),
          ),
        );
        double left(String part) {
          final at = shown.indexOf(part);
          return text
              .getBoxesForSelection(
                TextSelection(baseOffset: at, extentOffset: at + part.length),
              )
              .first
              .left;
        }

        // Right to left: the word, then "3.pdf" read left to right.
        expect(left('3'), lessThan(left('.')), reason: locale);
        expect(left('.'), lessThan(left('pdf')), reason: locale);
        expect(left('pdf'), lessThan(left('درس')), reason: locale);
      }
    });
  });

  testWidgets('a file that is not a PDF says what it is in Arabic', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        bubble(
          message(
            text: null,
            attachment: const ChatAttachment(
              assetId: 'd',
              sizeBytes: 9000,
              fileName: 'notes.docx',
              mimeType:
                  'application/vnd.openxmlformats-officedocument.'
                  'wordprocessingml.document',
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('مستند'), findsOneWidget);
    expect(find.textContaining('Document'), findsNothing);
  });

  group('screen reader', () {
    setUp(() => AppLocaleController.locale.value = const Locale('ar'));
    tearDown(() => AppLocaleController.locale.value = null);

    ChatAttachment media(String name, String mime) => ChatAttachment(
      assetId: name,
      fileName: name,
      mimeType: mime,
      sizeBytes: 9000,
    );

    testWidgets('a photo, a video and a sticker say what they are, and the '
        'tick is in Arabic', (tester) async {
      final semantics = tester.ensureSemantics();
      for (final (attachment, name) in [
        (media('p.jpg', 'image/jpeg'), 'صورة'),
        (media('v.mp4', 'video/mp4'), 'فيديو'),
        (media('sticker_1.webp', 'image/webp'), 'ملصق'),
      ]) {
        await tester.pumpWidget(
          app(bubble(message(text: null, attachment: attachment))),
        );
        expect(
          find.bySemanticsLabel(RegExp('(^|\n)$name(\n|\$)')),
          findsOneWidget,
          reason: name,
        );
        expect(find.bySemanticsLabel(RegExp('أُرسلت')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Sent')), findsNothing);
      }
      semantics.dispose();
    });

    testWidgets('a loaded photo is one item: its name, time and tap', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
        'WjR9awAAAABJRU5ErkJggg==',
      );
      ChatMessage photo(String id) =>
          message(text: null, attachment: media(id, 'image/jpeg'));
      Future<void> show({List<ChatMessage>? album}) => tester.pumpWidget(
        app(
          ConversationMessageBubble(
            message: photo('p.jpg'),
            isHighlighted: false,
            searchQuery: '',
            onRetry: () {},
            inlineImageBytes: png,
            onDownloadAttachment: () {},
            album: album,
            albumImageBytes: album == null ? null : [for (final _ in album) png],
            onOpenAlbumPhoto: (_) {},
          ),
        ),
      );

      await show();
      final one = tester
          .getSemantics(find.bySemanticsLabel(RegExp('صورة')))
          .getSemanticsData();
      expect(one.label, contains('أُرسلت'));
      expect(one.hasAction(SemanticsAction.tap), isTrue);

      // An album: every photo has its name on the part that opens it.
      await show(album: [photo('a.jpg'), photo('b.jpg'), photo('c.jpg')]);
      for (var i = 0; i < 3; i++) {
        final tile = tester
            .getSemantics(find.byKey(ValueKey('album-photo-$i')))
            .getSemanticsData();
        expect(tile.label, 'صورة', reason: '$i');
        expect(tile.hasAction(SemanticsAction.tap), isTrue);
      }
      semantics.dispose();
    });

    testWidgets('while selecting, a message is one named item', (tester) async {
      final semantics = tester.ensureSemantics();
      var picked = 0;
      for (final m in [
        message(isMe: false, text: 'hello'),
        message(
          isMe: false,
          text: null,
          attachment: media('p.jpg', 'image/jpeg'),
        ),
      ]) {
        await tester.pumpWidget(
          app(
            ConversationMessageBubble(
              message: m,
              isHighlighted: false,
              searchQuery: '',
              onRetry: () {},
              isGroup: true,
              selectionMode: true,
              isSelected: true,
              onSelect: () => picked++,
            ),
          ),
        );
        final words = m.text ?? 'صورة';
        final node = find.bySemanticsLabel(RegExp(words));
        expect(node, findsOneWidget);
        final data = tester.getSemantics(node).getSemanticsData();
        expect(data.label, contains('Sara'));
        expect(data.flagsCollection.isSelected, Tristate.isTrue);
        expect(data.hasAction(SemanticsAction.tap), isTrue);
      }
      expect(picked, 0);
      semantics.dispose();
    });
  });
}
