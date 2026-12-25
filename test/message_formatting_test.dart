// Formatting text while it is written: the shortcuts, the bar, the cursor and
// the selection.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/message_format.dart';
import 'package:nexus/utils/message_formatting.dart';
import 'package:nexus/widgets/composer_format_bar.dart';
import 'package:nexus/widgets/conversation_composer.dart';
import 'package:nexus/widgets/message_text_style.dart';

/// "a |b" has the cursor before b; "a [b]" has b selected.
TextEditingValue field(String text) {
  final caret = text.indexOf('|');
  if (caret >= 0) {
    return TextEditingValue(
      text: text.replaceFirst('|', ''),
      selection: TextSelection.collapsed(offset: caret),
    );
  }
  final start = text.indexOf('[');
  return TextEditingValue(
    text: text.replaceFirst('[', '').replaceFirst(']', ''),
    selection: TextSelection(
      baseOffset: start,
      extentOffset: text.indexOf(']') - 1,
    ),
  );
}

String written(TextEditingValue value) {
  final s = value.selection;
  return s.isCollapsed
      ? value.text.replaceRange(s.start, s.start, '|')
      : value.text
            .replaceRange(s.end, s.end, ']')
            .replaceRange(s.start, s.start, '[');
}

void main() {
  String toggle(String text, TextFormat format) =>
      written(toggleFormat(field(text), format));
  String finish(String text) => written(finishFormats(field(text)));

  group('selected text', () {
    test('gets the format and loses it, staying selected', () {
      for (final format in TextFormat.values.where((f) => f.isInline)) {
        final m = format.marker;
        for (final words in ['word', 'كلمة', 'كلمة and word']) {
          expect(toggle('a [$words] b', format), 'a $m[$words]$m b');
          expect(toggle('a $m[$words]$m b', format), 'a [$words] b');
          expect(toggle('a [$m$words$m] b', format), 'a [$words] b');
        }
      }
    });

    test('two formats on the same words', () {
      var text = toggle('[x]', TextFormat.bold);
      text = toggle(text, TextFormat.italic);
      expect(text, '***[x]***');
      expect(activeFormats(field(text)), {TextFormat.bold, TextFormat.italic});
      expect(toggle(text, TextFormat.bold), '*[x]*');
      expect(toggle(text, TextFormat.italic), '**[x]**');
    });

    test('spaces stay outside, part of a word means all of it', () {
      expect(toggle('a[ b ]c', TextFormat.bold), 'a[ **b** ]c');
      expect(toggle('he[ll]o', TextFormat.bold), '**he[ll]o**');
      expect(toggle('a [  ] b', TextFormat.bold), 'a [  ] b');
    });

    test('some of the bold words, or more than them', () {
      expect(
        toggle('**one [two] three**', TextFormat.bold),
        '**one** [two] **three**',
      );
      expect(toggle('**one [two]**', TextFormat.bold), '**one** [two]');
      final all = toggle('[a **b** c]', TextFormat.bold);
      expect(all.replaceAll(RegExp(r'[\[\]]'), ''), '**a b c**');
    });

    test('several lines: each one, but not its list mark', () {
      final done = toggle('[- a\n\n- b]', TextFormat.bold);
      expect(done.replaceAll(RegExp(r'[\[\]]'), ''), '- **a**\n\n- **b**');
      expect(
        toggle(done, TextFormat.bold).replaceAll(RegExp(r'[\[\]]'), ''),
        '- a\n\n- b',
      );
    });

    test('a selection made backwards stays backwards', () {
      final done = toggleFormat(
        const TextEditingValue(
          text: 'a b',
          selection: TextSelection(baseOffset: 3, extentOffset: 2),
        ),
        TextFormat.bold,
      );
      expect(done.text, 'a **b**');
      expect(done.selection.baseOffset, 5);
      expect(done.selection.extentOffset, 4);
    });
  });

  group('nothing selected', () {
    test('starts for what is typed next, and ends', () {
      expect(toggle('|', TextFormat.bold), '**|**');
      expect(toggle('**|**', TextFormat.bold), '|');
      expect(toggle('**|**', TextFormat.italic), '***|***');
      expect(toggle('***|***', TextFormat.bold), '*|*');
      expect(toggle('**hi|**', TextFormat.bold), '**hi**|');
      expect(toggle('**hi |**', TextFormat.bold), '**hi** |');
      expect(toggle('**hi *x|***', TextFormat.italic), '**hi *x*|**');
      expect(toggle('**hi *x |***', TextFormat.bold), '**hi *x** |*');
    });

    test('next to a word a space keeps the markers working', () {
      expect(toggle('hi|', TextFormat.bold), 'hi **|**');
      expect(toggle('|hi', TextFormat.bold), '**|** hi');
      expect(toggle('مرحبا|', TextFormat.italic), 'مرحبا *|*');
    });

    test('in a word: that word', () {
      expect(toggle('he|llo you', TextFormat.bold), '**he|llo** you');
      expect(toggle('**he|llo** you', TextFormat.bold), 'he|llo you');
    });

    test('code takes no other format', () {
      expect(toggle('`a |`', TextFormat.bold), '`a |`');
      expect(toggle('```\na|\n```', TextFormat.bold), '```\na|\n```');
    });

    test('what is on at the cursor', () {
      expect(activeFormats(field('**a |**')), {TextFormat.bold});
      expect(activeFormats(field('**|**')), {TextFormat.bold});
      expect(activeFormats(field('**a** |')), isEmpty);
      expect(activeFormats(field('- __a|__')), {
        TextFormat.bulletList,
        TextFormat.underline,
      });
      expect(activeFormats(field('```\n|\n```')), {TextFormat.codeBlock});
      expect(activeFormats(TextEditingValue.empty), isEmpty);
    });
  });

  test('lists and quotes work on whole lines', () {
    expect(toggle('a|b', TextFormat.bulletList), '- a|b');
    expect(toggle('- a|b', TextFormat.bulletList), 'a|b');
    expect(toggle('- a|b', TextFormat.numberedList), '1. a|b');
    expect(toggle('|', TextFormat.quote), '> |');
    expect(toggle('> a|', TextFormat.bulletList), '> - a|');
    expect(
      toggleFormat(field('[a\n\nb]\nc'), TextFormat.numberedList).text,
      '1. a\n\n2. b\nc',
    );
    expect(
      toggleFormat(field('[> a\n> b]'), TextFormat.quote).text,
      'a\nb',
    );
  });

  test('code blocks', () {
    expect(toggle('|', TextFormat.codeBlock), '```\n|\n```');
    expect(toggle('```\n|\n```', TextFormat.codeBlock), '|');
    expect(toggle('a [b\nc] d', TextFormat.codeBlock),
        'a \n```\n[b\nc]\n```\n d');
    expect(toggle('```\n[b\nc]\n```', TextFormat.codeBlock), '[b\nc]');
  });

  test('sending with a format still open', () {
    expect(finish('**hi |**'), '**hi** |');
    expect(finish('hi **|**'), 'hi |');
    expect(finish('hi ***|***'), 'hi |');
    expect(finish('```\n|\n```'), '|');
    for (final same in ['**hi|**', '2 *| 3', 'a|', '|', '** [a] **']) {
      expect(finish(same), same);
    }
  });

  group('in the composer', () {
    late TextEditingController controller;
    late FocusNode focus;
    var sent = <String>[];

    Future<void> open(
      WidgetTester tester, {
      double width = 400,
      Locale locale = const Locale('en'),
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 700);
      addTearDown(tester.view.reset);
      controller = MessageTextController();
      focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      sent = [];
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ConversationComposer(
                controller: controller,
                focusNode: focus,
                replyingTo: null,
                pendingOfflineCount: 0,
                isRecording: false,
                onSendText: () => sent.add(controller.text.trim()),
                onCancelReply: () {},
                onRetryAll: () {},
                onAttachmentPressed: () {},
                onStickerPressed: () {},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
    }

    /// Letters as a keyboard sends them, one by one at the cursor.
    Future<void> type(WidgetTester tester, String text) async {
      for (final char in text.characters) {
        final value = controller.value;
        final at = value.selection;
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: value.text.replaceRange(at.start, at.end, char),
            selection: TextSelection.collapsed(offset: at.start + char.length),
          ),
        );
        await tester.pump();
      }
    }

    LogicalKeyboardKey modifier() => switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.iOS => LogicalKeyboardKey.metaLeft,
      _ => LogicalKeyboardKey.controlLeft,
    };

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = false,
    }) async {
      await tester.sendKeyDownEvent(modifier());
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier());
      await tester.pump();
    }

    void select(int start, int end) => controller.selection = TextSelection(
      baseOffset: start,
      extentOffset: end,
    );

    testWidgets(
      'every shortcut, on selected words',
      (tester) async {
        await open(tester);
        for (final (key, shift, format) in [
          (LogicalKeyboardKey.keyB, false, TextFormat.bold),
          (LogicalKeyboardKey.keyI, false, TextFormat.italic),
          (LogicalKeyboardKey.keyU, false, TextFormat.underline),
          (LogicalKeyboardKey.keyX, true, TextFormat.strikethrough),
          (LogicalKeyboardKey.keyC, true, TextFormat.code),
        ]) {
          controller.text = 'one كلمة';
          select(4, 8);
          await tester.pump();
          await press(tester, key, shift: shift);
          final m = format.marker;
          expect(controller.text, 'one $mكلمة$m');
          expect(
            controller.selection.textInside(controller.text),
            'كلمة',
          );
          await press(tester, key, shift: shift);
          expect(controller.text, 'one كلمة');
        }
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );

    testWidgets('typing after a shortcut, then sending', (tester) async {
      await open(tester);
      await type(tester, 'hi');
      await press(tester, LogicalKeyboardKey.keyB);
      // A space first does not break it.
      await type(tester, ' there');
      expect(controller.text, 'hi **there**');
      await press(tester, LogicalKeyboardKey.keyB);
      await type(tester, ' يا سارة ');
      await press(tester, LogicalKeyboardKey.keyI);
      await type(tester, 'مرة ');
      expect(controller.text, 'hi **there** يا سارة *مرة *');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      expect(sent, ['hi **there** يا سارة *مرة*']);
    });

    testWidgets('a format goes on after Enter', (tester) async {
      await open(tester);
      await press(tester, LogicalKeyboardKey.keyB);
      await type(tester, 'one\ntwo');
      expect(controller.text, '**one**\n**two**');
      expect(MessageFormat.of(controller.text).text, 'one\ntwo');
      await press(tester, LogicalKeyboardKey.keyB);
      await type(tester, '\nthree');
      expect(controller.text, '**one**\n**two**\nthree');
    });

    testWidgets('plain typing is left alone', (tester) async {
      await open(tester);
      const text = '2 * 3 ** 4\n__ ~~ ` hello\n\nعامل ايه * تمام';
      await type(tester, text);
      expect(controller.text, text);
    });

    testWidgets('an Arabic keyboard layout uses the same keys', (tester) async {
      await open(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      expect(
        FormatShortcuts.of(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.keyB,
            logicalKey: LogicalKeyboardKey(0x0644),
            timeStamp: Duration.zero,
          ),
        ),
        TextFormat.bold,
      );
      // Held down, a key acts once.
      controller.text = 'كلمة';
      select(0, 4);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyB);
      // AltGr types characters.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(controller.text, '**كلمة**');
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets(
      'undo, redo, select all, copy, cut and paste stay the field\'s own',
      (tester) async {
        var clipboard = '';
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard = (call.arguments as Map)['text'] as String;
            }
            return switch (call.method) {
              'Clipboard.getData' => {'text': clipboard},
              'Clipboard.hasStrings' => {'value': clipboard.isNotEmpty},
              _ => null,
            };
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await open(tester);
        const pause = Duration(milliseconds: 600);
        await type(tester, 'word');
        await tester.pump(pause);
        await press(tester, LogicalKeyboardKey.keyA);
        expect(controller.selection.textInside(controller.text), 'word');
        await press(tester, LogicalKeyboardKey.keyB);
        await tester.pump(pause);
        expect(controller.text, '**word**');

        await press(tester, LogicalKeyboardKey.keyZ);
        await tester.pump(pause);
        expect(controller.text, 'word');
        await press(tester, LogicalKeyboardKey.keyZ, shift: true);
        await tester.pump(pause);
        expect(controller.text, '**word**');

        await press(tester, LogicalKeyboardKey.keyA);
        await press(tester, LogicalKeyboardKey.keyC);
        await tester.pump(pause);
        expect(clipboard, '**word**');
        expect(controller.text, '**word**');
        await press(tester, LogicalKeyboardKey.keyX);
        await tester.pump(pause);
        expect(controller.text, '');
        await press(tester, LogicalKeyboardKey.keyV);
        await tester.pump(pause);
        expect(controller.text, '**word**');
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      }),
    );

    testWidgets('the bar opens from the text menu, formats and shows what is '
        'on', (tester) async {
      await open(tester);
      await type(tester, 'hello');
      expect(find.byType(ComposerFormatBar), findsNothing);
      expect(find.byKey(const ValueKey('open-format-bar')), findsNothing);
      await tester.longPressAt(
        tester.getTopLeft(find.byType(EditableText)) + const Offset(20, 10),
      );
      await tester.pumpAndSettle();
      if (find.text('Text formatting').evaluate().isEmpty) {
        // Behind the menu's "more" button on a narrow screen.
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Text formatting'));
      await tester.pumpAndSettle();
      expect(find.byType(ComposerFormatBar), findsOneWidget);
      expect(controller.selection.textInside(controller.text), 'hello');

      bool lit(TextFormat f) => tester
          .widget<IconButton>(find.byKey(ValueKey('format-${f.name}')))
          .isSelected!;
      final bold = find.byKey(const ValueKey('format-bold'));
      expect(lit(TextFormat.bold), isFalse);
      await tester.tap(bold);
      await tester.pump();
      expect(controller.text, '**hello**');
      expect(focus.hasFocus, isTrue);
      expect(lit(TextFormat.bold), isTrue);
      expect(lit(TextFormat.italic), isFalse);
      controller.selection = const TextSelection.collapsed(offset: 9);
      await tester.pump();
      expect(lit(TextFormat.bold), isFalse);

      await tester.tap(find.byTooltip('Close text formatting'));
      await tester.pumpAndSettle();
      expect(find.byType(ComposerFormatBar), findsNothing);
    });

    testWidgets('a wide screen has a button for the bar', (tester) async {
      await open(tester, width: 1000, locale: const Locale('ar'));
      await tester.tap(find.byKey(const ValueKey('open-format-bar')));
      await tester.pump();
      expect(find.byTooltip('عريض (\u2066Ctrl+B\u2069)'), findsOneWidget);
      for (final format in TextFormat.values) {
        controller.clear();
        await tester.pump();
        await tester.tap(find.byKey(ValueKey('format-${format.name}')));
        await type(tester, 'x');
        expect(activeFormats(controller.value), {format});
      }
      expect(focus.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
