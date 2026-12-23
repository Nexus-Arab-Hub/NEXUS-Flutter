import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/widgets/conversation_avatar.dart';
import 'package:nexus/widgets/emoji_picker.dart';
import 'package:nexus/widgets/message_entrance.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:nexus/widgets/sticker_picker_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The last touches of the chat: a sent message's entrance, the emoji tab,
/// and groups told apart by their initials.
void main() {
  Widget app(Widget child, {bool still = false, String locale = 'en'}) =>
      MaterialApp(
        locale: Locale(locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: NexusScope(palette: NexusPalette.light, child: page!),
        ),
        home: Scaffold(
          body: Align(alignment: Alignment.topCenter, child: child),
        ),
      );

  group('entrance', () {
    const box = SizedBox(key: ValueKey('row'), width: 100, height: 40);
    double height(WidgetTester tester) =>
        tester.getSize(find.byType(MessageEntrance)).height;

    testWidgets('a sent message grows into place, once', (tester) async {
      Widget row({required bool play}) => app(
        Column(children: [MessageEntrance(play: play, child: box)]),
      );
      await tester.pumpWidget(row(play: true));
      expect(height(tester), lessThan(40));
      await tester.pump(const Duration(milliseconds: 80));
      expect(height(tester), inExclusiveRange(0, 40));
      // The next build of the list no longer asks for it: it still finishes.
      await tester.pumpWidget(row(play: false));
      await tester.pumpAndSettle();
      expect(height(tester), 40);
      await tester.pumpWidget(row(play: true));
      expect(height(tester), 40);
    });

    testWidgets('nothing moves with animations off, or for other messages', (
      tester,
    ) async {
      for (final (play, still) in [(true, true), (false, false)]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          app(
            Column(children: [MessageEntrance(play: play, child: box)]),
            still: still,
          ),
        );
        expect(height(tester), 40);
      }
    });
  });

  group('emoji', () {
    test('typed at the cursor, over a selection, or at the end', () {
      final c = TextEditingController(text: 'ab');
      insertEmoji(c, '😀');
      expect(c.text, 'ab😀');
      c.selection = const TextSelection.collapsed(offset: 1);
      insertEmoji(c, '🔥');
      expect(c.text, 'a🔥b😀');
      expect(c.selection.baseOffset, 3);
      c.selection = const TextSelection(baseOffset: 0, extentOffset: 4);
      insertEmoji(c, '👍');
      expect(c.text, '👍😀');
    });

    test('delete takes one whole character', () {
      final c = TextEditingController(text: 'x👨‍👩‍👧‍👦');
      deleteBeforeCursor(c);
      expect(c.text, 'x');
      deleteBeforeCursor(c);
      deleteBeforeCursor(c);
      expect(c.text, '');
    });

    test('every entry is one emoji, none twice in a group', () {
      for (final MapEntry(:key, :value) in kEmojiGroups.entries) {
        final all = value.split(' ');
        expect(all.toSet().length, all.length, reason: key);
        for (final e in all) {
          expect(e.characters.length, 1, reason: '$key: "$e"');
        }
      }
    });

    testWidgets('the tab types several into the message and remembers them', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final semantics = tester.ensureSemantics();
      final message = TextEditingController(text: 'hi ');
      late BuildContext page;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) {
              page = context;
              return const SizedBox();
            },
          ),
        ),
      );
      Future<void> open() async {
        showStickerPicker(page, composer: message);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      await open();
      expect(find.byType(EmojiPicker), findsNothing);
      await tester.tap(find.text('Emoji'));
      await tester.pumpAndSettle();

      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('emoji-😀')))
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('emoji-😀')));
      await tester.tap(find.byKey(const ValueKey('emoji-😃')));
      await tester.pumpAndSettle();
      expect(message.text, 'hi 😀😃');
      expect(find.byType(EmojiPicker), findsOneWidget, reason: 'stays open');
      expect(find.text('hi 😀😃'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('emoji-backspace')));
      await tester.pumpAndSettle();
      expect(message.text, 'hi 😀');

      Navigator.of(page).pop();
      await tester.pumpAndSettle();
      await open();
      await tester.pumpAndSettle();
      // Opens on the tab used last, with the recent ones first.
      expect(find.text('Recently used'), findsOneWidget);
      final x = [
        for (final e in ['😃', '😀'])
          tester.getCenter(find.byKey(ValueKey('emoji-$e'))).dx,
      ];
      expect(x[0], lessThan(x[1]));
      semantics.dispose();
    });
  });

  testWidgets('the emoji tab sends the message and closes the panel', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final message = TextEditingController();
    final sent = <String>[];
    late BuildContext page;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) {
            page = context;
            return const SizedBox();
          },
        ),
      ),
    );
    showStickerPicker(
      page,
      composer: message,
      onSendText: () {
        sent.add(message.text);
        message.clear();
      },
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Emoji'));
    await tester.pumpAndSettle();

    final send = find.byKey(const ValueKey('emoji-send'));
    VoidCallback? action() => tester.widget<IconButton>(send).onPressed;
    expect(action(), isNull, reason: 'nothing to send yet');
    expect(tester.getSize(send).shortestSide, greaterThanOrEqualTo(48));

    await tester.tap(find.byKey(const ValueKey('emoji-group-smileys')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('emoji-😀')));
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sent, ['😀']);
    expect(find.byType(EmojiPicker), findsNothing, reason: 'closed');
  });

  group('group initials', () {
    const apart = '\u200c';
    test('first letters of two words, without the article', () {
      expect(groupInitials('مشروع التخرج'), 'م$apartت');
      expect(groupInitials('العلوم'), 'ع$apartل');
      expect(groupInitials('Study Group'), 'S${apart}G');
      expect(groupInitials('🎓 study'), 'S${apart}T');
      expect(groupInitials('دفعة 2026'), 'د${apart}2');
      expect(groupInitials('🎉'), '');
      expect(groupInitials(''), '');
    });

    testWidgets('icon and letters fit at every size; icon alone without', (
      tester,
    ) async {
      for (final size in [40.0, 42.0, 48.0, 52.0, 84.0]) {
        await tester.pumpWidget(
          app(
            GroupConversationAvatar(
              conversationId: 'g',
              size: size,
              name: 'مشروع التخرج',
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.byIcon(Icons.groups_rounded), findsOneWidget);
        expect(find.text('م$apartت'), findsOneWidget);
      }
      await tester.pumpWidget(
        app(
          const GroupConversationAvatar(
            conversationId: 'g',
            size: 48,
            name: '🎉',
          ),
        ),
      );
      expect(find.byType(Text), findsNothing);
      expect(find.byIcon(Icons.groups_rounded), findsOneWidget);
    });
  });
}
