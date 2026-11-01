import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/text_match.dart';
import 'package:nexus/widgets/chat_search_navigation.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

ChatMessage msg(
  String id,
  String? text, {
  int? seq,
  String sender = 'Peer Person',
  String username = 'peer',
  bool deleted = false,
  ChatMessageKind kind = ChatMessageKind.text,
}) =>
    ChatMessage(
      localId: id,
      clientLabel: id,
      conversationId: 'c1',
      senderId: 'u-$sender',
      senderName: sender,
      senderUsername: username,
      senderAvatar: '',
      isMe: false,
      kind: deleted ? ChatMessageKind.deleted : kind,
      isDeleted: deleted,
      text: text,
      status: ChatMessageStatus.sent,
      seqId: seq,
      createdAt: DateTime(2026, 10, 31, 9),
    );

List<String> texts(String text, String query) => [
      for (final m in findSearchMatches(text, query))
        text.substring(m.start, m.end),
    ];

void main() {
  group('findSearchMatches', () {
    test('English: case-insensitive, every non-overlapping occurrence', () {
      expect(texts('Hello hello HELLO', 'hello'), ['Hello', 'hello', 'HELLO']);
      expect(texts('aaaa', 'aa'), ['aa', 'aa']);
    });

    test('query is trimmed; empty or too long finds nothing', () {
      expect(texts('see you', '  you  '), ['you']);
      expect(findSearchMatches('text', '   '), isEmpty);
      expect(findSearchMatches('ab', 'abc'), isEmpty);
    });

    test('Arabic', () {
      expect(texts('مرحبا بكم، مرحبا', 'مرحبا'), ['مرحبا', 'مرحبا']);
      expect(texts('السلام عليكم', 'عليكم'), ['عليكم']);
      expect(findSearchMatches('السلام عليكم', 'مرحبا'), isEmpty);
    });

    test('emoji: matched whole, never half a surrogate pair', () {
      const text = '🎉 party 🎉';
      expect(texts(text, '🎉'), ['🎉', '🎉']);
      expect(texts(text, 'party 🎉'), ['party 🎉']);
      // A lone high surrogate (half of 🎉) must not match inside the emoji.
      expect(findSearchMatches(text, '\uD83C'), isEmpty);
    });

    test('special-case letters keep offsets on the original text', () {
      // Dart folds 'İ' to 'i', so both spellings match, at the right offsets.
      const text = 'İSTANBUL istanbul';
      expect(findSearchMatches(text, 'istanbul'), [
        (start: 0, end: 8),
        (start: 9, end: 17),
      ]);
      expect(texts(text, 'istanbul'), ['İSTANBUL', 'istanbul']);
      // Offsets never run past the text, whatever the letters.
      for (final t in ['İİİ x', 'ßẞ x', 'ǅǄǆ x', 'ΣΑΣ σας']) {
        for (final m in findSearchMatches(t, 'x')) {
          expect(m.end <= t.length, isTrue, reason: t);
        }
        expect(() => texts(t, 'σ'), returnsNormally, reason: t);
      }
    });
  });

  group('ChatMessage.matchesQuery searches message text only', () {
    test('matches the text, ignoring case', () {
      expect(msg('1', 'See you Tomorrow').matchesQuery('tomorrow'), isTrue);
    });

    test('does not match sender name, username, id or labels', () {
      final m = msg('1', 'hi', seq: 42, sender: 'Sara Ahmed', username: 'sara');
      expect(m.matchesQuery('sara'), isFalse);
      expect(m.matchesQuery('ahmed'), isFalse);
      expect(m.matchesQuery('seq#42'), isFalse);
      expect(m.matchesQuery('u-'), isFalse);
    });

    test('does not match placeholders of deleted or voice messages', () {
      expect(msg('1', 'secret', deleted: true).matchesQuery('secret'), isFalse);
      expect(msg('2', null, deleted: true).matchesQuery('deleted'), isFalse);
      expect(
        msg('3', null, kind: ChatMessageKind.voice).matchesQuery('voice'),
        isFalse,
      );
    });
  });

  group('ChatSearchState', () {
    final base = [
      msg('a', 'meeting at 9'),
      msg('b', 'lunch'),
      msg('c', 'the Meeting moved'),
      msg('d', 'ok'),
      msg('e', 'meeting room 2'),
    ];

    test('a new query selects the newest match', () {
      final s = ChatSearchState()..setQuery('meeting', base);
      expect([for (final m in s.matchesFor(base)) m.localId], ['a', 'c', 'e']);
      expect(s.activeLocalIdFor(base), 'e');
      expect(s.activeIndexFor(base), 2);
    });

    test('up goes older, down newer, no wrap at either end', () {
      final s = ChatSearchState()..setQuery('meeting', base);
      expect(s.canStepNewer(base), isFalse);
      expect(s.step(1, base), isFalse, reason: 'already newest');

      expect(s.step(-1, base), isTrue);
      expect(s.activeLocalIdFor(base), 'c');
      expect(s.step(-1, base), isTrue);
      expect(s.activeLocalIdFor(base), 'a');
      expect(s.canStepOlder(base), isFalse);
      expect(s.step(-1, base), isFalse, reason: 'already oldest');
      expect(s.activeLocalIdFor(base), 'a');
    });

    test('no results: nothing active, both arrows disabled', () {
      final s = ChatSearchState()..setQuery('zzz', base);
      expect(s.matchesFor(base), isEmpty);
      expect(s.activeLocalIdFor(base), isNull);
      expect(s.canStepOlder(base), isFalse);
      expect(s.canStepNewer(base), isFalse);
    });

    test('an older message inserted mid-list keeps the same active message',
        () {
      final s = ChatSearchState()..setQuery('meeting', base);
      s.step(-1, base); // on 'c'

      final withOlder = [msg('z', 'early meeting'), ...base];
      expect(s.activeLocalIdFor(withOlder), 'c');
      expect(s.matchesFor(withOlder).length, 4);
      expect(s.activeIndexFor(withOlder), 2, reason: 'index moved, id kept');
    });

    test('a new matching message arriving does not move the current result',
        () {
      final s = ChatSearchState()..setQuery('meeting', base);
      s.step(-1, base); // on 'c'

      final withNewer = [...base, msg('f', 'meeting tomorrow?')];
      expect(s.activeLocalIdFor(withNewer), 'c');
      expect(s.matchesFor(withNewer).length, 4);
      expect(s.canStepNewer(withNewer), isTrue);
    });

    test('if the current result is deleted, the match at its place takes over',
        () {
      final s = ChatSearchState()..setQuery('meeting', base);
      s.step(-1, base); // on 'c' (index 1)

      final withoutC = [for (final m in base) if (m.localId != 'c') m];
      expect(s.activeLocalIdFor(withoutC), 'e');

      final noneLeft = [msg('x', 'nothing here')];
      expect(s.activeLocalIdFor(noneLeft), isNull);
    });

    test('changing the query starts again from the newest match', () {
      final s = ChatSearchState()..setQuery('meeting', base);
      s.step(-1, base);
      s.setQuery('lunch', base);
      expect(s.activeLocalIdFor(base), 'b');
    });

    test('results are reused until the query or the messages change', () {
      final s = ChatSearchState()..setQuery('meeting', base);
      final first = s.matchesFor(base);
      expect(identical(s.matchesFor(base), first), isTrue);
      expect(identical(s.matchesFor([...base]), first), isFalse);
    });

    test('clear drops everything', () {
      final s = ChatSearchState()..setQuery('meeting', base);
      s.clear();
      expect(s.hasQuery, isFalse);
      expect(s.matchesFor(base), isEmpty);
      expect(s.activeLocalIdFor(base), isNull);
    });
  });

  group('message highlight', () {
    Future<List<TextSpan>> highlightedSpans(
      WidgetTester tester,
      String text,
      String query, {
      bool active = false,
    }) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ConversationMessageBubble(
            message: msg('m', text),
            isHighlighted: false,
            searchQuery: query,
            isActiveSearchMatch: active,
            onRetry: () {},
            onDeleteUnsent: () {},
          ),
        ),
      ));
      final spans = <TextSpan>[];
      for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
        rich.text.visitChildren((span) {
          if (span is TextSpan && span.style?.backgroundColor != null) {
            spans.add(span);
          }
          return true;
        });
      }
      return spans;
    }

    testWidgets('every counted match is highlighted, including inside a link',
        (tester) async {
      const text = 'Hello there, hello https://example.com/hello';
      final spans = await highlightedSpans(tester, text, 'hello');

      expect(findSearchMatches(text, 'hello').length, 3);
      expect([for (final s in spans) s.text], ['Hello', 'hello', 'hello']);
      expect(spans.last.recognizer, isA<TapGestureRecognizer>(),
          reason: 'the highlighted part of the link stays tappable');
    });

    testWidgets('Arabic and emoji are highlighted exactly', (tester) async {
      final arabic = await highlightedSpans(tester, 'أهلا وسهلا أهلا', 'أهلا');
      expect([for (final s in arabic) s.text], ['أهلا', 'أهلا']);

      final emoji = await highlightedSpans(tester, 'Go 🚀 now 🚀', '🚀');
      expect([for (final s in emoji) s.text], ['🚀', '🚀']);
    });

    testWidgets('the current result is a stronger colour than other results',
        (tester) async {
      final other = await highlightedSpans(tester, 'see you', 'you');
      final current =
          await highlightedSpans(tester, 'see you', 'you', active: true);

      expect(other.single.style!.backgroundColor, const Color(0xFFFFE08A));
      expect(current.single.style!.backgroundColor, const Color(0xFFFFB020));
    });

    testWidgets('no query, no highlight', (tester) async {
      expect(await highlightedSpans(tester, 'see you', ''), isEmpty);
    });
  });
}
