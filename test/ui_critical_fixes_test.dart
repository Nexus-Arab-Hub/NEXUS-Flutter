import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/widgets/chat_preview_text.dart';
import 'package:nexus/widgets/detailed_workspace_card.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

Widget _app(Widget child, {Locale? locale, double textScale = 1}) =>
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(body: child),
        ),
      ),
    );

const _style = TextStyle(fontSize: 13);

void main() {
  group('chat previews: icon + the app language, no emoji', () {
    test('stored previews are read back', () {
      expect(ChatPreviewParts.parse('🎤 Voice message · 0:06').kind,
          ChatPreviewKind.voice);
      expect(ChatPreviewParts.parse('🎤 Voice message · 0:06').extra,
          ' · 0:06');
      expect(ChatPreviewParts.parse('📷 Photo').kind, ChatPreviewKind.photo);
      expect(ChatPreviewParts.parse('🏷️ Sticker').kind,
          ChatPreviewKind.sticker);
      expect(ChatPreviewParts.parse('📎 notes.pdf').extra, 'notes.pdf');
      expect(ChatPreviewParts.parse('IMG_2024.jpg').kind,
          ChatPreviewKind.photo);
      expect(ChatPreviewParts.parse('hello there').kind, ChatPreviewKind.text);
    });

    testWidgets('Arabic shows Arabic words and a vector icon', (tester) async {
      await tester.pumpWidget(_app(
        const Column(children: [
          ChatPreviewText('🎤 Voice message · 0:06', style: _style),
          ChatPreviewText('📷 Photo', style: _style),
          ChatPreviewText('🏷️ Sticker', style: _style),
        ]),
        locale: const Locale('ar'),
      ));
      expect(find.text('رسالة صوتية · 0:06'), findsOneWidget);
      expect(find.text('صورة'), findsOneWidget);
      expect(find.text('ملصق'), findsOneWidget);
      expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
      expect(find.textContaining('🎤'), findsNothing);
      expect(find.textContaining('Photo'), findsNothing);
    });

    testWidgets('plain text is shown unchanged, without an icon',
        (tester) async {
      await tester.pumpWidget(
          _app(const ChatPreviewText('see you tomorrow', style: _style)));
      expect(find.text('see you tomorrow'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
    });
  });

  group('workspace card grows with the text size', () {
    final workspace = WorkspaceModel.fromJson({
      'id': 'w1',
      'name': 'Graduation project',
      'description': 'Final year project for the AI department',
      'students_count': 5,
    });

    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('no overflow at ${scale}x text', (tester) async {
        await tester.pumpWidget(_app(
          Builder(builder: (context) {
            return Center(
              child: SizedBox(
                width: 360,
                height: DetailedWorkspaceCard.classCardHeightFor(
                  MediaQuery.textScalerOf(context),
                ),
                child: DetailedWorkspaceCard(
                  workspace: workspace,
                  classCard: true,
                  latestTitle: 'Next lab quiz',
                  latestTime: DateTime(2026, 11, 22),
                ),
              ),
            );
          }),
          textScale: scale,
        ));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }

    test('height is 120 at default size and larger at 2x', () {
      expect(
          DetailedWorkspaceCard.classCardHeightFor(TextScaler.noScaling), 120);
      expect(
          DetailedWorkspaceCard.classCardHeightFor(
              const TextScaler.linear(2)),
          greaterThan(150));
    });
  });

  group('touch targets are at least 48 dp', () {
    testWidgets('header icon button', (tester) async {
      await tester.pumpWidget(_app(Center(
        child: GlassIconButton(
          icon: const Icon(Icons.notifications_none_rounded),
          tooltip: 'Notifications',
          onPressed: () {},
        ),
      )));
      final size = tester.getSize(find.byType(GlassIconButton));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    });

    testWidgets('compact button: 40 px look, 48 px tap area', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_app(Center(
        child: NexusButton(
          label: 'Edit profile',
          compact: true,
          onPressed: () => taps++,
        ),
      )));
      final box = tester.getRect(find.byType(NexusButton));
      expect(box.height, greaterThanOrEqualTo(48));
      // A tap 2 px inside the top edge (outside the 40 px fill) still counts.
      await tester.tapAt(Offset(box.center.dx, box.top + 2));
      expect(taps, 1);
      // TalkBack's focus box covers the same 48 px.
      final handle = tester.ensureSemantics();
      final node = tester.getSemantics(find.bySemanticsLabel('Edit profile'));
      expect(node.rect.height, greaterThanOrEqualTo(48));
      handle.dispose();
    });
  });
}
