import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/message_format.dart';
import 'package:nexus/widgets/chat_preview_text.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/text_with_meta.dart';

ChatMessage message(String text) => ChatMessage(
  localId: 'm1',
  conversationId: 'c1',
  senderId: 'sara',
  senderName: 'Sara',
  isMe: false,
  kind: ChatMessageKind.text,
  text: text,
  status: ChatMessageStatus.delivered,
  seqId: 1,
  createdAt: DateTime.utc(2026, 12, 25),
);

void main() {
  const letters = {
    TextFormat.bold: 'b',
    TextFormat.italic: 'i',
    TextFormat.underline: 'u',
    TextFormat.strikethrough: 's',
    TextFormat.code: 'c',
    TextFormat.codeBlock: 'C',
  };

  /// [raw] as shown, with each formatted part as <b:words>, <bi:words>...
  String shown(String raw) {
    final format = MessageFormat.of(raw);
    var text = format.text;
    for (final part in format.parts.reversed) {
      final look = [
        for (final MapEntry(:key, :value) in letters.entries)
          if (part.has(key)) value,
      ].join();
      text = text.replaceRange(
        part.start,
        part.end,
        '<$look:${text.substring(part.start, part.end)}>',
      );
    }
    return text;
  }

  List<(TextFormat, String)> blocks(String raw) {
    final format = MessageFormat.of(raw);
    return [
      for (final b in format.blocks)
        (b.format, format.text.substring(b.start, b.end)),
    ];
  }

  test('**words** are bold, without the asterisks', () {
    expect(shown('**مهم**: الاجتماع بكرة'), '<b:مهم>: الاجتماع بكرة');
    expect(
      shown('**one** and (**two words**), ok'),
      '<b:one> and (<b:two words>), ok',
    );
    expect(shown('👍 **تمام**، شكرا'), '👍 <b:تمام>، شكرا');
    expect(shown('**a**\n**b**'), '<b:a>\n<b:b>');
    expect(shown('**مُهِمٌّ** جدا'), '<b:مُهِمٌّ> جدا');
    // A phone keyboard's space after the word.
    expect(shown('**word ** next'), '<b:word > next');
  });

  test('italic, underline, strikethrough and code', () {
    expect(shown('*مائل* and *x*'), '<i:مائل> and <i:x>');
    expect(shown('__under__, ~~gone~~!'), '<u:under>, <s:gone>!');
    expect(shown('run `flutter test`.'), 'run <c:flutter test>.');
    // Nothing else is read in code.
    expect(shown('`**a** *b*` **c**'), '<c:**a** *b*> <b:c>');
  });

  test('several in one message, and one inside another', () {
    expect(
      shown('**bold** *تقيل* __u__ ~~s~~ `c`'),
      '<b:bold> <i:تقيل> <u:u> <s:s> <c:c>',
    );
    expect(shown('***both***'), '<bi:both>');
    expect(shown('**a *b* c**'), '<b:a ><bi:b><b: c>');
    expect(shown('*a **b***'), '<i:a ><bi:b>');
    expect(shown('***a** b*'), '<bi:a><i: b>');
    expect(shown('**__~~x~~__**'), '<bus:x>');
    expect(shown('**`x`**'), '<bc:x>');
  });

  test('code blocks keep their lines and are read as written', () {
    expect(shown('```\na *b*\n  - c\n```'), '<C:a *b*\n  - c>');
    expect(shown('see:\n```dart\nvoid main() {}\n```\nok'),
        'see:\n<C:void main() {}>\nok');
    // Only a known language is left out.
    expect(shown('```hello\nworld```'), '<C:hello\nworld>');
    // In the middle of a line it gets lines of its own.
    expect(shown('run ```a b``` now'), 'run \n<C:a b>\nnow');
    expect(blocks('x\n```\na\n\nb\n```'), [(TextFormat.codeBlock, 'a\n\nb')]);
    expect(shown('```\nnever closed'), '```\nnever closed');
    expect(shown('``````'), '``````');
  });

  test('lists and quotes', () {
    expect(shown('- milk\n* **bread**\n  - rye'), '• milk\n• <b:bread>\n  • rye');
    expect(shown('1. واحد\n2. two'), '1. واحد\n2. two');
    expect(shown('> *قال* كذا\n> \n> وكذا\nرد'), '<i:قال> كذا\n\nوكذا\nرد');
    expect(blocks('hi\n> a\n> b\nc\n> d'), [
      (TextFormat.quote, 'a\nb'),
      (TextFormat.quote, 'd'),
    ]);
    expect(shown('> - a'), '• a');
    for (final text in ['-5', '- ', '-', '>5', '>', 'a - b', 'a > b', '->x']) {
      expect(shown(text), text);
      expect(blocks(text), isEmpty);
    }
  });

  test('unmatched markers and ordinary text stay as they were written', () {
    for (final text in [
      '2*3*4 = 24',
      '٢*٣*٤',
      '2 * 3 * 4',
      '2 ** 3 ** 4',
      'f**k',
      '**',
      '***',
      '****',
      '*',
      '__',
      '~~',
      '`',
      '``',
      '` `',
      '**open',
      'closed**',
      '__open ~~and `more',
      '**starts here\nends there**',
      '** spaces **',
      'one * only',
      'a**b**',
      'my__file__name.txt',
      '_one_',
      '~one~',
      '^_^ -_- *_*',
      "it`s and that`s",
      '',
    ]) {
      expect(shown(text), text);
    }
  });

  test('a link keeps its own markers, and can be formatted', () {
    const link = 'https://a.example/*x*/__b__?q=**y**z';
    expect(shown(link), link);
    expect(
      shown('*see https://a.example/*?q=1'),
      '*see https://a.example/*?q=1',
    );
    expect(shown('**https://a.example/b**'), '<b:https://a.example/b>');
    expect(shown('__https://a.example/b__.'), '<u:https://a.example/b>.');
  });

  test('code reads left to right in an Arabic message', () {
    expect(
      MessageFormat.of('اكتب `a = b;` هنا').text,
      'اكتب \u2066a = b;\u2069 هنا',
    );
    // Nothing hidden where it is not needed, so that search finds it.
    expect(MessageFormat.of('شغل `flutter run` بس').text, 'شغل flutter run بس');
    expect(MessageFormat.of('type `a = b;` here').text, 'type a = b; here');
    expect(
      MessageFormat.of('الكود:\n```\nif (a) {\n}\n```').text,
      // The lines are equally long, so they start under each other.
      'الكود:\n\u2066if (a) {\u2069\n\u2066}${'\u00A0' * 7}\u2069',
    );
  });

  test('a very long message full of asterisks is read at once', () {
    void read(String raw) {
      final watch = Stopwatch()..start();
      MessageFormat.of(raw);
      expect(watch.elapsedMilliseconds, lessThan(1500));
    }

    for (final marker in ['*', '**', '__', '~~', '`', '```', '> ', '- ']) {
      read('${marker}a ' * 20000);
      read('$marker${'a ' * 30000}');
      read('ا\n${'$marker a$marker\n' * 10000}');
    }
    read('`${'a' * 60000}` ا');
    read('https://a.b/* ' * 5000);
  });

  test('searching finds what is seen', () {
    expect(message('**مهم** جدا').matchesQuery('مهم جدا'), isTrue);
    expect(message('**مهم** جدا').matchesQuery('*'), isFalse);
    expect(message('2*3').matchesQuery('*'), isTrue);
  });

  test('previews and notifications have no markers', () {
    final l10n = lookupAppLocalizations(const Locale('ar'));
    expect(ChatPreviewParts.plainLine('**مهم**: بكرة', l10n), 'مهم: بكرة');
    expect(
      ChatPreviewParts.plainLine('*a* __b__ ~~c~~ `d`', l10n),
      'a b c d',
    );
    expect(ChatPreviewParts.plainLine('```\ncode\n```', l10n), 'code');
    expect(ChatPreviewParts.plainLine('> رأي', l10n), 'رأي');
  });

  testWidgets('a code block has a box, a quote a bar at its reading side', (
    tester,
  ) async {
    Future<RenderTextWithMeta> draw(String text) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ConversationMessageBubble(
              message: message(text),
              isHighlighted: false,
              searchQuery: '',
              onRetry: () {},
              onDeleteUnsent: () {},
            ),
          ),
        ),
      );
      return tester.renderObject<RenderTextWithMeta>(find.byType(TextWithMeta));
    }

    var drawn = await draw('look\n```\na\nb\n```');
    final box = drawn.blockShapes.single.$1;
    expect(box.width, greaterThan(drawn.size.width));
    expect(box.top, greaterThan(0));
    // The time is under the code, not in it.
    expect(drawn.metaInline, isFalse);
    expect(box.bottom, lessThan(drawn.size.height));

    drawn = await draw('> said this\nanswer');
    expect(drawn.blockShapes.single.$1.right, lessThan(0));
    drawn = await draw('> قال كذا\nرد');
    expect(drawn.blockShapes.single.$1.left, greaterThan(0));
    drawn = await draw('plain');
    expect(drawn.blockShapes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('in a message: bold words, links and search together', (
    tester,
  ) async {
    Future<TextSpan> build(String text, [String search = '']) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ConversationMessageBubble(
              message: message(text),
              isHighlighted: false,
              searchQuery: search,
              onRetry: () {},
              onDeleteUnsent: () {},
            ),
          ),
        ),
      );
      final plain = MessageFormat.of(text).text;
      return tester
              .widgetList<RichText>(find.byType(RichText))
              .map((w) => w.text)
              .firstWhere((s) => s.toPlainText() == plain)
          as TextSpan;
    }

    List<(String, bool)> parts(TextSpan span) => [
      for (final child in span.children!.cast<TextSpan>())
        (child.text!, child.style?.fontWeight == FontWeight.w700),
    ];

    expect(parts(await build('read **this part** now')), [
      ('read ', false),
      ('this part', true),
      (' now', false),
    ]);
    // Edited while it is on screen.
    expect(parts(await build('read **all of it**')), [
      ('read ', false),
      ('all of it', true),
    ]);
    // The match starts before the bold part and ends inside it.
    final found = await build('read **this part** now', 'ad th');
    expect(found.toPlainText(), 'read this part now');
    expect(
      found.children!
          .cast<TextSpan>()
          .where((s) => s.style?.backgroundColor != null)
          .map((s) => s.text)
          .join(),
      'ad th',
    );
    final link = await build('open **www.example.com/a** now');
    final tappable = link.children!.cast<TextSpan>().singleWhere(
      (s) => s.recognizer != null,
    );
    expect(tappable.text, 'www.example.com/a');
    expect(tappable.style!.fontWeight, FontWeight.w700);
    expect(tappable.style!.decoration, TextDecoration.underline);
    // Every other look, with the search colour over the code's own.
    final all = await build('*i* __u__ ~~s~~ `co de` __~~us~~__', 'de');
    TextStyle look(String words) => all.children!
        .cast<TextSpan>()
        .firstWhere((s) => s.text == words)
        .style!;
    expect(look('i').fontStyle, FontStyle.italic);
    expect(look('u').decoration, TextDecoration.underline);
    expect(look('s').decoration, TextDecoration.lineThrough);
    expect(
      look('us').decoration,
      TextDecoration.combine([
        TextDecoration.underline,
        TextDecoration.lineThrough,
      ]),
    );
    expect(look('co ').fontFamily, 'monospace');
    expect(look('co ').backgroundColor, isNotNull);
    expect(look('de').fontFamily, 'monospace');
    expect(look('de').backgroundColor, const Color(0xFFFFE08A));
    expect(tester.takeException(), isNull);
  });
}
