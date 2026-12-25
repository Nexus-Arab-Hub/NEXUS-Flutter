import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/message_format.dart';
import 'package:nexus/widgets/chat_preview_text.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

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
  /// [raw] as shown, with its bold parts in <>.
  String shown(String raw) {
    final format = MessageFormat.of(raw);
    var text = format.text;
    for (final part in format.bold.reversed) {
      text = text.replaceRange(
        part.start,
        part.end,
        '<${text.substring(part.start, part.end)}>',
      );
    }
    return text;
  }

  test('*words* are bold, without the asterisks', () {
    expect(shown('*مهم*: الاجتماع بكرة'), '<مهم>: الاجتماع بكرة');
    expect(shown('*one* and (*two words*), ok'), '<one> and (<two words>), ok');
    expect(shown('👍 *تمام*، شكرا'), '👍 <تمام>، شكرا');
    expect(shown('*a*\n*b*'), '<a>\n<b>');
    expect(shown('*x*'), '<x>');
    expect(shown('*مُهِمٌّ* جدا'), '<مُهِمٌّ> جدا');
  });

  test('other asterisks stay as they were written', () {
    for (final text in [
      '2*3*4 = 24',
      '٢*٣*٤',
      '* milk\n* bread',
      'f**k',
      '**',
      '***',
      '*',
      'five * six * seven',
      '*starts here\nends there*',
      'one * only',
      'a*b*',
      '',
    ]) {
      expect(shown(text), text);
    }
  });

  test('a link keeps its own asterisks, and can be bold', () {
    const link = 'https://a.example/*x*/b?q=*y*z';
    expect(shown(link), link);
    expect(shown('*see https://a.example/*?q=1'), '*see https://a.example/*?q=1');
    expect(shown('*https://a.example/b*'), '<https://a.example/b>');
    expect(shown('*https://a.example/b*.'), '<https://a.example/b>.');
  });

  test('a very long message full of asterisks is read at once', () {
    final watch = Stopwatch()..start();
    MessageFormat.of('*a ' * 20000);
    MessageFormat.of('*${'a ' * 30000}');
    expect(watch.elapsedMilliseconds, lessThan(1500));
  });

  test('searching finds what is seen', () {
    expect(message('*مهم* جدا').matchesQuery('مهم جدا'), isTrue);
    expect(message('*مهم* جدا').matchesQuery('*'), isFalse);
    expect(message('2*3').matchesQuery('*'), isTrue);
  });

  test('previews and notifications have no asterisks', () {
    final l10n = lookupAppLocalizations(const Locale('ar'));
    expect(ChatPreviewParts.plainLine('*مهم*: بكرة', l10n), 'مهم: بكرة');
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

    expect(parts(await build('read *this part* now')), [
      ('read ', false),
      ('this part', true),
      (' now', false),
    ]);
    // Edited while it is on screen.
    expect(parts(await build('read *all of it*')), [
      ('read ', false),
      ('all of it', true),
    ]);
    // The match starts before the bold part and ends inside it.
    final found = await build('read *this part* now', 'ad th');
    expect(found.toPlainText(), 'read this part now');
    expect(
      found.children!
          .cast<TextSpan>()
          .where((s) => s.style?.backgroundColor != null)
          .map((s) => s.text)
          .join(),
      'ad th',
    );
    final link = await build('open *www.example.com/a* now');
    final tappable = link.children!.cast<TextSpan>().singleWhere(
      (s) => s.recognizer != null,
    );
    expect(tappable.text, 'www.example.com/a');
    expect(tappable.style!.fontWeight, FontWeight.w700);
    expect(tappable.style!.decoration, TextDecoration.underline);
    expect(tester.takeException(), isNull);
  });
}
