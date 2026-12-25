// The message field shows the formats while the message is written.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/theme/app_typography.dart';
import 'package:nexus/models/message_format.dart';
import 'package:nexus/widgets/message_text_style.dart';

void main() {
  late MessageTextController controller;

  Future<void> open(WidgetTester tester) async {
    controller = MessageTextController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextField(
            controller: controller,
            maxLines: null,
            style: AppTypography.message(Colors.black),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
  }

  /// The field's words and their looks: b, i, u, s, c, or - for a marker.
  Future<List<(String, String)>> drawn(
    WidgetTester tester,
    String text, {
    int? cursor,
    TextRange composing = TextRange.empty,
  }) async {
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: cursor ?? text.length),
      composing: composing,
    );
    await tester.pump();
    final span =
        tester.state<EditableTextState>(find.byType(EditableText))
                .renderEditable
                .text!
            as TextSpan;
    // Never a letter more or less: the cursor depends on it.
    expect(span.toPlainText(), text);
    return [
      for (final part in (span.children ?? [span]).cast<TextSpan>())
        (
          part.text ?? '',
          [
            if (part.style?.fontWeight == FontWeight.w700) 'b',
            if (part.style?.fontStyle == FontStyle.italic) 'i',
            if (part.style?.decoration?.contains(TextDecoration.underline) ??
                false)
              'u',
            if (part.style?.decoration?.contains(TextDecoration.lineThrough) ??
                false)
              's',
            if (part.style?.fontFamily == 'monospace') 'c',
            if (part.style?.color != null &&
                part.style!.color != Colors.black)
              '-',
          ].join(),
        ),
    ];
  }

  testWidgets('every format looks as it will once sent', (tester) async {
    await open(tester);
    expect(await drawn(tester, 'a **مهم** *i*'), [
      ('a ', ''),
      ('**', '-'),
      ('مهم', 'b'),
      ('**', '-'),
      (' ', ''),
      ('*', '-'),
      ('i', 'i'),
      ('*', '-'),
    ]);
    expect(await drawn(tester, '__u__~~x'), [('__u__~~x', '')]);
    expect(await drawn(tester, '__u__ ~~s~~ `c`'), [
      ('__', '-'),
      ('u', 'u'),
      ('__', '-'),
      (' ', ''),
      ('~~', '-'),
      ('s', 's'),
      ('~~', '-'),
      (' ', ''),
      ('`', '-'),
      ('c', 'c'),
      ('`', '-'),
    ]);
    expect(await drawn(tester, '```\nx = 1\n```'), [
      ('```\n', '-'),
      ('x = 1', 'c'),
      ('\n```', '-'),
    ]);
    expect(await drawn(tester, '- a\n> b'), [
      ('-', '-'),
      (' a\n', ''),
      ('> ', '-'),
      ('b', ''),
    ]);
  });

  test('a line under or through words has their colour', () {
    final part = MessageFormat.of('__a__').parts.single;
    const base = TextStyle(color: Colors.white, decorationColor: Colors.black);
    expect(
      base.merge(formattedMessageStyle(part, base, null)).decorationColor,
      Colors.white,
    );
  });

  testWidgets('a space before the closing marker does not switch it off', (
    tester,
  ) async {
    await open(tester);
    for (final (text, look) in [
      ('*word *', 'i'),
      ('**word **', 'b'),
      ('`word `', 'c'),
    ]) {
      final marker = look == 'b' ? 2 : 1;
      final parts = await drawn(tester, text, cursor: text.length - marker);
      expect(parts[1], ('word ', look));
    }
  });

  testWidgets('the word the keyboard is completing stays underlined', (
    tester,
  ) async {
    await open(tester);
    expect(
      await drawn(
        tester,
        'a **one two**',
        cursor: 11,
        composing: const TextRange(start: 8, end: 11),
      ),
      [('a ', ''), ('**', '-'), ('one ', 'b'), ('two', 'bu'), ('**', '-')],
    );
    expect(
      await drawn(
        tester,
        'plain',
        composing: const TextRange(start: 0, end: 5),
      ),
      contains(('plain', 'u')),
    );
  });

  testWidgets('ordinary and very long text is drawn plain', (tester) async {
    await open(tester);
    for (final text in ['', 'hello', '2*3*4', '**open', '**a** ' * 3000]) {
      expect(await drawn(tester, text), [(text, '')]);
    }
    // The longest text that is formatted, read again for one more letter.
    final long = '**a** ' * 1600;
    await drawn(tester, long);
    final watch = Stopwatch()..start();
    controller.value = TextEditingValue(
      text: '${long}b',
      selection: TextSelection.collapsed(offset: long.length + 1),
    );
    controller.buildTextSpan(
      context: tester.element(find.byType(EditableText)),
      withComposing: true,
    );
    debugPrint('FIELD_MS ${long.length} ${watch.elapsedMicroseconds / 1000}');
    final usual = Stopwatch()..start();
    for (var i = 0; i < 100; i++) {
      controller.text = 'اهلا **بيك** في *البيت* يا فندم، نتقابل بكرة $i';
      controller.buildTextSpan(
        context: tester.element(find.byType(EditableText)),
        withComposing: true,
      );
    }
    debugPrint('FIELD_MS usual ${usual.elapsedMicroseconds / 100000}');
  });
}
