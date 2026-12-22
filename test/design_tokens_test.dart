import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

/// WCAG 2.x contrast ratio.
double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + .05) / (lo + .05);
}

void main() {
  group('palette contrast (WCAG 2.2 AA)', () {
    for (final p in [NexusPalette.light, NexusPalette.night]) {
      final mode = p.isDark ? 'dark' : 'light';
      final text = <String, (Color, Color)>{
        'ink on surface': (p.ink, p.glassTop),
        'ink-2 on surface': (p.ink2, p.glassTop),
        'ink-3 on surface': (p.ink3, p.glassTop),
        'ink-3 on ground': (p.ink3, p.ground),
        'ink-3 on sunk': (p.ink3, p.inputFill),
        'white on primary': (Colors.white, p.primary),
        'accent on surface': (p.accent, p.glassTop),
        'soft pair': (p.softInk, p.soft),
        'danger on surface': (p.danger, p.glassTop),
        'danger pair': (p.dangerInk, p.dangerSoft),
        'warning pair': (p.warningInk, p.warningSoft),
        'info pair': (p.infoInk, p.infoSoft),
        'success pair': (p.successInk, p.successSoft),
        'gold on surface': (p.gold, p.glassTop),
        'gold pair': (p.goldInk, p.goldSoft),
        'white on hero': (Colors.white, p.hero),
        'hero ink-2 on hero': (p.heroInk2, p.hero),
      };
      text.forEach((name, pair) {
        test('$mode: $name is at least 4.5:1', () {
          expect(contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
        });
      });
      test('$mode: control edges are at least 3:1', () {
        expect(contrast(p.inputBorder, p.glassTop), greaterThanOrEqualTo(3));
      });
      test('$mode: every chip tone is readable', () {
        for (final tone in NexusTone.values) {
          if (tone == NexusTone.hero) continue; // drawn on the hero only
          final c = nexusToneColors(tone, p);
          expect(
            contrast(c.fg, c.bg),
            greaterThanOrEqualTo(4.5),
            reason: '$tone',
          );
        }
      });
      test('$mode: workspace tints keep their ink at 6.5:1', () {
        for (final t in nexusWorkspaceTints) {
          expect(
            contrast(t.ink(p), t.fill(p)),
            greaterThanOrEqualTo(6.5),
            reason: t.name,
          );
        }
      });
    }
  });

  test('burgundy stays the brand colour', () {
    expect(NexusPalette.light.primary, const Color(0xFF7A1426));
    expect(NexusPalette.light.hero, const Color(0xFF7A1426));
  });

  test('lerp reaches both ends, new roles included', () {
    final end = NexusPalette.lerp(NexusPalette.light, NexusPalette.night, 1);
    expect(end.goldSoft, NexusPalette.night.goldSoft);
    final mid = NexusPalette.lerp(NexusPalette.light, NexusPalette.night, .5);
    expect(mid.warningSoft, isNot(NexusPalette.light.warningSoft));
    expect(mid.hero, isNot(NexusPalette.night.hero));
  });

  test('radius ladder: containers rounder than controls', () {
    expect(NexusRadius.sm, lessThan(NexusRadius.md));
    expect(NexusRadius.md, lessThan(NexusRadius.lg));
    expect(NexusRadius.lg, lessThan(NexusRadius.xl));
    expect(NexusMaterialTheme.rCard, NexusRadius.lg);
  });

  test('type scale never goes below 12', () {
    final p = NexusPalette.light;
    for (final s in [
      NexusText.display(p),
      NexusText.headline(p),
      NexusText.titleL(p),
      NexusText.titleM(p),
      NexusText.titleS(p),
      NexusText.bodyL(p),
      NexusText.bodyM(p),
      NexusText.labelL(p),
      NexusText.labelM(p),
      NexusText.labelS(p),
      NexusText.cap(p),
      NexusText.small(p),
    ]) {
      expect(s.fontSize, greaterThanOrEqualTo(12));
      expect(s.fontFamily, 'IBM Plex Sans Arabic');
    }
  });

  group('workspace tint and monogram', () {
    test('the same key always gets the same tint', () {
      expect(
        nexusWorkspaceTint('ws-42').name,
        nexusWorkspaceTint('ws-42').name,
      );
      final names = {
        for (var i = 0; i < 64; i++) nexusWorkspaceTint('ws-$i').name,
      };
      expect(names.length, greaterThan(4));
    });
    test('monograms', () {
      expect(nexusMonogram('Computer Networks'), 'CN');
      expect(nexusMonogram('  linear   algebra '), 'LA');
      expect(nexusMonogram('Biology'), 'BI');
      expect(nexusMonogram('شبكات الحاسب'), 'شا');
      expect(nexusMonogram(''), '');
    });
  });

  Widget app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: NexusMaterialTheme.of(NexusPalette.light),
    home: Scaffold(body: Center(child: child)),
  );

  group('date stamp', () {
    final now = DateTime(2026, 12, 16, 10);

    testWidgets('today: "Today" over the day, in the due-soon tone', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(NexusDateStamp(date: DateTime(2026, 12, 16, 23, 59), now: now)),
      );
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('16'), findsOneWidget);
      final box = tester.widget<Container>(
        find.byKey(const ValueKey('date-stamp')),
      );
      expect(
        (box.decoration! as BoxDecoration).color,
        NexusPalette.light.warningSoft,
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('date-stamp'))),
        const Size(52, 56),
      );
    });

    testWidgets('overdue reads red; screen readers get the full date', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        app(NexusDateStamp(date: DateTime(2026, 12, 14, 23, 59), now: now)),
      );
      final box = tester.widget<Container>(
        find.byKey(const ValueKey('date-stamp')),
      );
      expect(
        (box.decoration! as BoxDecoration).color,
        NexusPalette.light.dangerSoft,
      );
      expect(find.text('Mon'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Monday, December 14, 2026'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('far dates show the month; done work is neutral', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(NexusDateStamp(date: DateTime(2027, 1, 9), now: now, done: true)),
      );
      expect(find.text('Jan'), findsOneWidget);
      expect(find.text('9'), findsOneWidget);
      final box = tester.widget<Container>(
        find.byKey(const ValueKey('date-stamp')),
      );
      expect(
        (box.decoration! as BoxDecoration).color,
        NexusPalette.light.inputFill,
      );
    });

    testWidgets('Arabic', (tester) async {
      await tester.pumpWidget(
        app(
          NexusDateStamp(date: DateTime(2026, 12, 16, 23, 59), now: now),
          locale: const Locale('ar'),
        ),
      );
      expect(find.text('اليوم'), findsOneWidget);
    });
  });

  group('list group', () {
    Widget rows(TextDirection d) => Directionality(
      textDirection: d,
      child: const SizedBox(
        width: 360,
        child: NexusListGroup(
          dividerInset: 76,
          children: [
            SizedBox(height: 68, child: Text('One')),
            SizedBox(height: 68, child: Text('Two')),
          ],
        ),
      ),
    );

    for (final d in TextDirection.values) {
      testWidgets('dividers start where the text starts ($d)', (tester) async {
        await tester.pumpWidget(app(rows(d)));
        final group = tester.getRect(find.byType(NexusListGroup));
        final line = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey('list-group-divider-1')),
            matching: find.byType(Divider),
          ),
        );
        if (d == TextDirection.ltr) {
          expect(line.left, closeTo(group.left + 1 + 76, 1));
          expect(line.right, closeTo(group.right - 1, 1));
        } else {
          expect(line.right, closeTo(group.right - 1 - 76, 1));
          expect(line.left, closeTo(group.left + 1, 1));
        }
      });
    }
  });

  group('controls', () {
    testWidgets('buttons are pills; compact keeps a 48 dp touch area', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 300,
                child: NexusButton(
                  key: const ValueKey('big'),
                  label: 'Submit task',
                  onPressed: () {},
                ),
              ),
              NexusButton(
                key: const ValueKey('compact'),
                label: 'Resend',
                compact: true,
                onPressed: () {},
              ),
            ],
          ),
        ),
      );
      expect(tester.getSize(find.byKey(const ValueKey('big'))).height, 52);
      expect(
        tester.getSize(find.byKey(const ValueKey('compact'))).height,
        greaterThanOrEqualTo(48),
      );
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byKey(const ValueKey('big')),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.borderRadius, BorderRadius.circular(NexusRadius.full));
    });

    testWidgets('a disabled button uses a muted fill', (tester) async {
      await tester.pumpWidget(
        app(
          const SizedBox(
            width: 300,
            child: NexusButton(label: 'Submit task', onPressed: null),
          ),
        ),
      );
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(NexusButton),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, NexusPalette.light.glassBorder);
    });

    testWidgets('header icon buttons are 48 dp circles', (tester) async {
      await tester.pumpWidget(
        app(
          GlassIconButton(
            icon: const Icon(Icons.notifications_none_rounded),
            tooltip: 'Notifications',
            onPressed: () {},
          ),
        ),
      );
      expect(tester.getSize(find.byType(GlassIconButton)), const Size(48, 48));
    });

    testWidgets('chips are pills', (tester) async {
      await tester.pumpWidget(
        app(const NexusToneChip(label: 'Reviewed', tone: NexusTone.gold)),
      );
      final box = tester.widget<Container>(
        find.descendant(
          of: find.byType(NexusToneChip),
          matching: find.byType(Container),
        ),
      );
      final deco = box.decoration! as BoxDecoration;
      expect(deco.borderRadius, BorderRadius.circular(NexusRadius.full));
      expect(deco.color, NexusPalette.light.goldSoft);
    });
  });
}
