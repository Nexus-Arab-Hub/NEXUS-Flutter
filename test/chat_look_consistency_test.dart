import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/conversation_avatar.dart';
import 'package:nexus/widgets/chat_reactions.dart';
import 'package:nexus/widgets/chat_list_item.dart';
import 'package:nexus/core/theme/app_typography.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/local_storage/daos/message_search.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/utils/date_formatting.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/message_search_row.dart';
import 'package:nexus/widgets/message_status_tick.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

class _Hit implements MessageHit {
  _Hit(this.sent);
  final DateTime sent;
  @override
  String get account => 'me';
  @override
  String get conversationId => 'c';
  @override
  String get localId => 'm';
  @override
  int? get seqId => 1;
  @override
  String get senderId => 'me';
  @override
  String get createdAt => sent.toUtc().toIso8601String();
  @override
  String get snippet => 'مرحبا';
  @override
  List<SearchRange> get ranges => const [];
}

/// One look across the chat: font, colors, language and dates.
void main() {
  Widget app(Widget child, NexusPalette p, {String locale = 'ar'}) =>
      MaterialApp(
        theme: NexusMaterialTheme.of(p),
        locale: Locale(locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: NexusScope(
          palette: p,
          child: Scaffold(body: Center(child: child)),
        ),
      );

  TextStyle drawn(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(find.text(text)).text.style!;

  testWidgets('menus use the app font', (tester) async {
    await tester.pumpWidget(
      app(
        PopupMenuButton<int>(
          itemBuilder: (_) => [
            const PopupMenuItem(value: 1, child: Text('نسخ')),
          ],
        ),
        NexusPalette.light,
      ),
    );
    await tester.tap(find.byType(PopupMenuButton<int>));
    await tester.pumpAndSettle();
    expect(drawn(tester, 'نسخ').fontFamily, AppTypography.sansFamily);
  });

  ChatMessage message({ChatAttachment? voice}) => ChatMessage(
    localId: 'm',
    conversationId: 'c',
    senderId: 'me',
    senderName: 'me',
    text: 'هلا',
    createdAt: DateTime.now().subtract(const Duration(minutes: 30)),
    isMe: true,
    status: voice == null ? ChatMessageStatus.failed : ChatMessageStatus.sent,
    kind: voice == null ? ChatMessageKind.text : ChatMessageKind.voice,
    attachment: voice,
  );

  testWidgets('Retry and Delete follow light and dark', (tester) async {
    for (final p in [NexusPalette.light, NexusPalette.night]) {
      await tester.pumpWidget(
        app(
          ConversationMessageBubble(
            message: message(),
            isHighlighted: false,
            searchQuery: '',
            onRetry: () {},
            isGroup: false,
          ),
          p,
        ),
      );
      await tester.pumpAndSettle();
      final ar = lookupAppLocalizations(const Locale('ar'));
      expect(drawn(tester, ar.retry).color, p.softInk);
      final pill = tester.widget<Container>(
        find
            .ancestor(of: find.text(ar.retry), matching: find.byType(Container))
            .first,
      );
      expect((pill.decoration! as BoxDecoration).color, p.soft);
    }
  });

  testWidgets('the speed button: app font, named in Arabic', (tester) async {
    await tester.pumpWidget(
      app(
        ConversationMessageBubble(
          message: message(
            voice: const ChatAttachment(
              assetId: 'a',
              fileName: 'voice_1.m4a',
              mimeType: 'audio/mp4',
              sizeBytes: 9,
              duration: Duration(seconds: 5),
            ),
          ),
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          isGroup: false,
          onPlayVoice: (_) {},
          isPlayingVoice: true,
          voiceSpeed: 1.5,
          onVoiceSpeed: () {},
        ),
        NexusPalette.light,
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byTooltip('سرعة التشغيل: 1.5×'), findsOneWidget);
    expect(drawn(tester, '1.5×').fontFamily, AppTypography.sansFamily);
  });

  ChatConversation direct({int unread = 0}) => ChatConversation(
    id: 'conversation-1',
    name: 'Huda',
    avatarUrl: '',
    lastMessage: 'See you',
    timestamp: DateTime(2026, 1, 5, 10),
    unreadCount: unread,
    isOnline: false,
    type: ChatType.direct,
    members: const [
      ChatMember(
        userId: 'me',
        displayName: 'Me',
        username: 'me',
        avatarUrl: '',
        role: ConversationRole.member,
        isMe: true,
      ),
      ChatMember(
        userId: 'huda-id',
        displayName: 'Huda',
        username: 'huda',
        avatarUrl: '',
        role: ConversationRole.member,
      ),
    ],
  );

  testWidgets('an unread chat stands out from a read one', (tester) async {
    for (final p in [NexusPalette.light, NexusPalette.night]) {
      Future<List<TextStyle>> row(int unread) async {
        final chat = direct(unread: unread);
        await tester.pumpWidget(app(ChatListItem(chat: chat, onTap: () {}), p));
        return [
          drawn(tester, 'Huda'),
          drawn(tester, 'See you'),
          drawn(
            tester,
            formatChatListTime(
              chat.timestamp,
              lookupAppLocalizations(const Locale('ar')),
            ),
          ),
        ];
      }

      final read = await row(0);
      final unread = await row(3);
      for (var i = 0; i < 3; i++) {
        expect(
          unread[i].fontWeight!.value,
          greaterThan(read[i].fontWeight!.value),
        );
      }
      expect(unread[1].color, p.ink);
      expect(unread[2].color, p.accent);
      expect(read[2].color, p.ink3);
    }
  });

  test('a person has one avatar colour: their own id, not the chat id', () {
    expect(conversationToneKey(direct()), 'huda-id');
    expect(
      conversationToneKey(direct().copyWith(type: ChatType.group)),
      'conversation-1',
    );
  });

  testWidgets('a message not sent is as readable as a sent one', (
    tester,
  ) async {
    for (final p in [NexusPalette.light, NexusPalette.night]) {
      await tester.pumpWidget(
        app(
          ConversationMessageBubble(
            message: message(),
            isHighlighted: false,
            searchQuery: '',
            onRetry: () {},
            isGroup: false,
          ),
          p,
        ),
      );
      await tester.pumpAndSettle();
      final fill = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((b) => b.decoration)
          .whereType<ShapeDecoration>()
          .map((d) => d.gradient)
          .whereType<LinearGradient>()
          .first;
      for (final c in fill.colors) {
        final behind = Color.alphaBlend(c, p.ground).computeLuminance();
        expect(1.05 / (behind + .05), greaterThanOrEqualTo(4.5));
      }
    }
  });

  testWidgets('chat sheets are one design: full width, title, close', (
    tester,
  ) async {
    for (final open in <void Function(BuildContext)>[
      (c) => showMoreReactionsSheet(c),
      (c) => showConversationDeleteChoice(c, onDeleteForMe: () {}),
      (c) => showReactionsSheet(
        c,
        reactions: [
          ChatReaction(userId: 'a', emoji: '👍', createdAt: DateTime(2026)),
        ],
        currentUserId: 'me',
        nameOf: (_) => 'Huda',
        onRemoveMine: (_) {},
      ),
    ]) {
      await tester.pumpWidget(
        app(
          Builder(
            builder: (c) => TextButton(
              onPressed: () => open(c),
              child: const Text('open'),
            ),
          ),
          NexusPalette.light,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final frame = find.byType(NexusSheetFrame);
      expect(frame, findsOneWidget);
      expect(
        find.descendant(of: frame, matching: find.byType(NexusSheetHeader)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('إغلاق'));
      await tester.pumpAndSettle();
      expect(frame, findsNothing);
    }
  });

  testWidgets('a message not sent is marked in the error color', (
    tester,
  ) async {
    for (final p in [NexusPalette.light, NexusPalette.night]) {
      await tester.pumpWidget(
        app(
          const ChatListMessageTick(
            status: ChatMessageStatus.failed,
            isGroup: false,
            readReceiptsEnabled: true,
          ),
          p,
        ),
      );
      expect(tester.widget<Icon>(find.byType(Icon)).color, p.danger);
    }
  });

  testWidgets('search results are dated like the chat list, digits 0-9', (
    tester,
  ) async {
    final sent = DateTime.now().subtract(const Duration(days: 40));
    await tester.pumpWidget(
      app(
        MessageSearchRow(
          hit: _Hit(sent),
          photo: null,
          onTap: () {},
          chat: ChatConversation(
            id: 'c',
            name: 'هدى',
            avatarUrl: '',
            lastMessage: '',
            timestamp: sent,
            unreadCount: 0,
            isOnline: false,
            type: ChatType.direct,
          ),
        ),
        NexusPalette.light,
      ),
    );
    final ar = lookupAppLocalizations(const Locale('ar'));
    final stamp = formatChatListTime(sent, ar);
    expect(find.text(stamp), findsOneWidget);
    expect(stamp, isNot(matches(RegExp('[٠-٩]'))));
  });

  testWidgets('no unread chats: no number, never a 0', (tester) async {
    await tester.pumpWidget(
      app(
        NexusSegmentedTabs(
          labels: const ['الكل', 'غير مقروءة', 'المجموعات'],
          counts: const [4, 0, 2],
          hideZeroCounts: true,
          selected: 0,
          onChanged: (_) {},
        ),
        NexusPalette.light,
      ),
    );
    expect(find.text('0'), findsNothing);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  test('roles are named in the language of the screen', () {
    final ar = lookupAppLocalizations(const Locale('ar'));
    expect(ConversationRole.admin.labelIn(ar), ar.admin);
    expect(ConversationRole.owner.labelIn(ar), ar.roleOwner);
  });

  test('one maroon in the chat', () {
    expect(kChatAccentColor, NexusPalette.light.primary);
  });
}
