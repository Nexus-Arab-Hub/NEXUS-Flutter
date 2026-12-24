import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/chat_media_viewer.dart';
import 'package:nexus/screens/chat_photo_review_screen.dart';
import 'package:nexus/screens/sticker_creator_screen.dart';
import 'package:nexus/widgets/chat_theme.dart';
import 'package:nexus/widgets/message_menu.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

double contrast(Color a, Color b) {
  final l = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (l[1] + .05) / (l[0] + .05);
}

void main() {
  // Real letter widths: the test font's letters are wider than the app's.
  setUpAll(() async {
    final font = FontLoader('IBM Plex Sans Arabic');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      font.addFont(
        rootBundle.load('assets/fonts/IBMPlexSansArabic-$weight.ttf'),
      );
    }
    await font.load();
  });

  Widget app(Widget home, NexusPalette p, {String lang = 'en'}) => MaterialApp(
    locale: Locale(lang),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (_, child) => NexusScope(palette: p, child: child!),
    home: home,
  );

  for (final p in [NexusPalette.light, NexusPalette.night]) {
    final mode = p.isDark ? 'dark' : 'light';

    testWidgets('$mode: the hint in a text box can be read', (tester) async {
      final text = TextEditingController();
      addTearDown(text.dispose);
      await tester.pumpWidget(
        app(
          Scaffold(body: NexusInput(controller: text, hintText: 'hint')),
          p,
        ),
      );
      final hint = tester
          .widget<TextField>(find.byType(TextField))
          .decoration!
          .hintStyle!
          .color!;
      for (final fill in [p.inputFill, p.inputFocusFill]) {
        expect(
          contrast(Color.alphaBlend(hint, fill), fill),
          greaterThanOrEqualTo(4.5),
        );
      }
    });

    testWidgets('$mode: Delete is red and readable in every menu', (
      tester,
    ) async {
      const delete = NexusMenuItem(
        value: 1,
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
        danger: true,
      );
      Future<void> check(Color surface) async {
        final label = tester.widget<Text>(find.text('Delete')).style!.color!;
        final icon = tester
            .widget<Icon>(find.byIcon(Icons.delete_outline_rounded))
            .color!;
        expect(icon, label);
        expect(contrast(label, surface), greaterThanOrEqualTo(4.5));
        // Red, not a near-white tint of it.
        expect(HSVColor.fromColor(label).saturation, greaterThan(.35));
      }

      await tester.pumpWidget(
        app(
          Scaffold(
            body: Column(
              children: [
                NexusMenuButton<int>(items: const [delete], onSelected: (_) {}),
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showMessageMenu<int>(
                      context,
                      measure: () => const Rect.fromLTWH(20, 200, 200, 40),
                      alignRight: false,
                      label: 'message',
                      items: const [delete],
                    ),
                    child: const Text('message menu'),
                  ),
                ),
              ],
            ),
          ),
          p,
        ),
      );
      await tester.tap(find.text('message menu'));
      await tester.pumpAndSettle();
      await check(ChatColors.received(p));
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(NexusMenuButton<int>));
      await tester.pumpAndSettle();
      await check(p.glassTop);
    });

    testWidgets('$mode: date hint, progress bar and spinner can be seen', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Column(
              children: [
                NexusPickerField(
                  text: 'mm/dd/yyyy',
                  placeholder: true,
                  onTap: () {},
                ),
                const NexusBar(value: .5),
                const NexusLoader(),
              ],
            ),
          ),
          p,
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      final hint = tester.widget<Text>(find.text('mm/dd/yyyy')).style!.color!;
      expect(
        contrast(Color.alphaBlend(hint, p.inputFill), p.inputFill),
        greaterThanOrEqualTo(4.5),
      );

      final track = tester
          .widget<ColoredBox>(
            find.descendant(
              of: find.byType(NexusBar),
              matching: find.byType(ColoredBox),
            ),
          )
          .color;
      final fill =
          (tester
                      .widget<DecoratedBox>(
                        find.descendant(
                          of: find.byType(NexusBar),
                          matching: find.byType(DecoratedBox),
                        ),
                      )
                      .decoration
                  as BoxDecoration)
              .color!;
      expect(
        contrast(fill, Color.alphaBlend(track, p.glassTop)),
        greaterThanOrEqualTo(3),
      );

      final spinner = tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .color!;
      expect(contrast(spinner, p.glassTop), greaterThanOrEqualTo(3));
    });

    testWidgets('$mode: empty code boxes can be seen, in their own place', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.reset);
      final texts = List.generate(6, (_) => TextEditingController());
      final nodes = List.generate(6, (_) => FocusNode());
      addTearDown(() {
        for (final t in texts) {
          t.dispose();
        }
        for (final n in nodes) {
          n.dispose();
        }
      });
      await tester.pumpWidget(
        app(
          Scaffold(
            body: NexusOtpField(
              controllers: texts,
              focusNodes: nodes,
              onChanged: (_, _) {},
            ),
          ),
          p,
        ),
      );
      await tester.pump(const Duration(seconds: 1));

      final edges = tester
          .widgetList<Container>(
            find.descendant(
              of: find.byType(NexusOtpField),
              matching: find.byType(Container),
            ),
          )
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.border)
          .whereType<Border>()
          .toList();
      expect(edges, hasLength(6));
      for (final e in edges) {
        expect(contrast(e.top.color, p.glassTop), greaterThanOrEqualTo(3));
      }

      // Not pushed to one side: the same room left and right.
      final fields = find.byType(TextField);
      expect(
        tester.getRect(fields.first).left,
        moreOrLessEquals(360 - tester.getRect(fields.last).right, epsilon: .1),
      );
    });

    testWidgets('$mode: sticker controls can be read, in Arabic too', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      // The screen's backdrop takes the user's own light / dark choice.
      final theme = NexusThemeController.instance;
      final before = theme.value;
      theme.value = p.isDark;
      addTearDown(() => theme.value = before);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 1400);
      addTearDown(tester.view.reset);
      final picture = img.encodePng(img.Image(width: 8, height: 8));
      await tester.pumpWidget(
        app(StickerCreatorScreen(initialImage: picture), p, lang: 'ar'),
      );
      await tester.pump(const Duration(milliseconds: 100));

      for (final shape in ['مستدير', 'دائرة', 'كامل']) {
        expect(find.text(shape), findsOneWidget);
      }
      expect(find.text('Rounded'), findsNothing);

      final place = tester.widget<Text>(find.text('أسفل')).style!.color!;
      expect(contrast(place, p.glassTop), greaterThanOrEqualTo(4.5));
      final chosen = tester
          .widgetList<Container>(find.byType(Container))
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.border)
          .whereType<Border>()
          .where((b) => b.top.width == 3)
          .single;
      expect(contrast(chosen.top.color, p.glassTop), greaterThanOrEqualTo(3));
    });
  }

  for (final lang in ['en', 'ar']) {
    for (final (width, scale) in [(320.0, 1.0), (360.0, 1.0), (360.0, 1.3)]) {
      testWidgets('$lang: sticker buttons show their whole label at '
          '$width px, text x$scale', (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 1600);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await tester.pumpWidget(
          app(const StickerCreatorScreen(), NexusPalette.light, lang: lang),
        );
        await tester.pump(const Duration(milliseconds: 100));
        final labels = find.descendant(
          of: find.byType(NexusButton),
          matching: find.byType(RichText),
        );
        for (final e in labels.evaluate()) {
          final text = e.renderObject! as RenderParagraph;
          expect(
            text.size.width,
            greaterThanOrEqualTo(
              text.getMaxIntrinsicWidth(double.infinity) - .01,
            ),
            reason: text.text.toPlainText(),
          );
        }
      });
    }
  }

  testWidgets('the words over a white full-screen photo can be read', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);
    final white = img.Image(width: 36, height: 74);
    img.fill(white, color: img.ColorRgb8(255, 255, 255));
    final bytes = img.encodePng(white);
    final items = [
      for (final id in ['1', '2'])
        ChatMessage(
          localId: id,
          conversationId: 'c1',
          senderId: 'u2',
          senderName: 'Sara',
          isMe: false,
          kind: ChatMessageKind.attachment,
          text: '',
          attachment: const ChatAttachment(
            assetId: 'a',
            fileName: 'p.png',
            mimeType: 'image/png',
            sizeBytes: 1,
          ),
          status: ChatMessageStatus.sent,
          seqId: 1,
          createdAt: DateTime(2026, 12, 8, 10, 30),
        ),
    ];
    final screen = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: screen,
        child: app(
          ChatMediaViewer(
            items: items,
            initialIndex: 0,
            resolveFile: (_) async => null,
            previewBytes: (_) => bytes,
          ),
          NexusPalette.light,
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    late ByteData pixels;
    await tester.runAsync(() async {
      final shot = await (screen.currentContext!.findRenderObject()!
              as RenderRepaintBoundary)
          .toImage();
      pixels = (await shot.toByteData())!;
      shot.dispose();
    });
    Color at(Offset o) {
      final i = (o.dy.round() * 360 + o.dx.round()) * 4;
      return Color.fromARGB(
        255,
        pixels.getUint8(i),
        pixels.getUint8(i + 1),
        pixels.getUint8(i + 2),
      );
    }

    expect(at(const Offset(180, 300)), Colors.white, reason: 'the photo');
    for (final words in ['Sara', '08/12/2026, 10:30 AM', '10:30 AM']) {
      final box = tester.getRect(find.text(words));
      final behind = at(box.centerLeft - const Offset(8, 0));
      expect(
        contrast(const Color(0xFFD9D9D9), behind),
        greaterThanOrEqualTo(4.5),
        reason: words,
      );
    }
    // Between the white frame and the white photo of the open thumbnail.
    final open = tester.getRect(find.byKey(const ValueKey('media-thumb-0')));
    expect(
      contrast(at(open.centerLeft + const Offset(4, 0)), Colors.white),
      greaterThanOrEqualTo(3),
    );

    // The shade lets taps through: one on it hides the bars.
    await tester.tapAt(const Offset(180, 80));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.byKey(const ValueKey('media-top-shade')),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity,
      0,
    );
  });

  testWidgets('a code reads left to right in Arabic too', (tester) async {
    final texts = List.generate(6, (_) => TextEditingController());
    final nodes = List.generate(6, (_) => FocusNode());
    addTearDown(() {
      for (final t in texts) {
        t.dispose();
      }
      for (final n in nodes) {
        n.dispose();
      }
    });
    await tester.pumpWidget(
      app(
        Scaffold(
          body: NexusOtpField(
            controllers: texts,
            focusNodes: nodes,
            onChanged: (_, _) {},
          ),
        ),
        NexusPalette.light,
        lang: 'ar',
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(
      Directionality.of(tester.element(find.byType(NexusOtpField))),
      TextDirection.rtl,
    );
    await tester.enterText(find.byType(TextField).first, '123456');
    await tester.pump(const Duration(seconds: 1));
    final xs = [
      for (final d in ['1', '2', '3', '4', '5', '6'])
        tester.getCenter(find.text(d)).dx,
    ];
    expect(xs, orderedEquals([...xs]..sort()));
  });

  // The burgundy of buttons is 2.5:1 on dark cards; [NexusPalette.accent] is
  // the same burgundy in light mode and a readable rose in dark mode.
  test('no spinner or refresh ring is drawn in the button burgundy', () {
    final burgundy = RegExp(
      r'(Circular|Linear)ProgressIndicator\([^;{}]*?\bcolor:\s*p\.primary\b'
      r'|RefreshIndicator\(\s*color:\s*p\.primary\b',
    );
    final found = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            burgundy.hasMatch(f.readAsStringSync()))
          f.path,
    ];
    expect(found, isEmpty);
  });

  testWidgets('the chosen photo of a review is framed in white', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('review_frame');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException catch (_) {}
    });
    await tester.pumpWidget(
      app(
        ChatPhotoReviewScreen(
          files: [
            for (final n in ['a.mp4', 'b.mp4'])
              PlatformFile(name: n, path: '${dir.path}/$n', size: 1),
          ],
        ),
        NexusPalette.light,
      ),
    );
    Color frame(int i) {
      final box = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byKey(ValueKey('review-thumb-$i')),
          matching: find.byType(AnimatedContainer),
        ),
      );
      return ((box.decoration! as BoxDecoration).border! as Border).top.color;
    }

    expect([frame(0), frame(1)], [Colors.white, Colors.transparent]);
    await tester.tap(find.byKey(const ValueKey('review-thumb-1')));
    await tester.pumpAndSettle();
    expect([frame(0), frame(1)], [Colors.transparent, Colors.white]);
  });
}
