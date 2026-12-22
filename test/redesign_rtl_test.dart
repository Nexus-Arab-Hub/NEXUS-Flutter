import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/main_layout.dart';
import 'package:nexus/widgets/detailed_workspace_card.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

Widget _app(Widget child, {TextDirection dir = TextDirection.ltr}) =>
    MaterialApp(
      locale: Locale(dir == TextDirection.rtl ? 'ar' : 'en'),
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

void main() {
  for (final dir in TextDirection.values) {
    testWidgets('switch thumb sits at the end edge when on ($dir)', (t) async {
      await t.pumpWidget(
        _app(NexusSwitch(value: true, onChanged: (_) {}), dir: dir),
      );
      await t.pumpAndSettle();
      final track = t.getRect(find.byType(NexusSwitch));
      final thumb = t.getRect(
        find
            .descendant(
              of: find.byType(AnimatedAlign),
              matching: find.byType(Container),
            )
            .first,
      );
      if (dir == TextDirection.ltr) {
        expect(thumb.center.dx, greaterThan(track.center.dx));
      } else {
        expect(thumb.center.dx, lessThan(track.center.dx));
      }
    });

    testWidgets('progress bar fills from the start edge ($dir)', (t) async {
      await t.pumpWidget(
        _app(const SizedBox(width: 200, child: NexusBar(value: .25)), dir: dir),
      );
      await t.pumpAndSettle();
      final bar = t.getRect(find.byType(NexusBar));
      final fill = t.getRect(find.byType(FractionallySizedBox));
      final filled = t.getRect(
        find.descendant(
          of: find.byType(FractionallySizedBox),
          matching: find.byType(DecoratedBox),
        ),
      );
      expect(fill.width, closeTo(bar.width, 1));
      if (dir == TextDirection.ltr) {
        expect(filled.left, closeTo(bar.left, 1));
      } else {
        expect(filled.right, closeTo(bar.right, 1));
      }
    });

    testWidgets('workspace card chevron points toward the end ($dir)', (
      t,
    ) async {
      final workspace = WorkspaceModel.fromJson({
        'id': 'w1',
        'name': 'Computer Networks',
        'students_count': 32,
      });
      await t.pumpWidget(
        _app(
          SizedBox(
            width: 360,
            height: DetailedWorkspaceCard.classCardHeight,
            child: DetailedWorkspaceCard(workspace: workspace, classCard: true),
          ),
          dir: dir,
        ),
      );
      await t.pump();
      // Only the self-mirroring chevron is used: no manual double flip.
      expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
      final card = t.getRect(find.byType(DetailedWorkspaceCard));
      final chevron = t.getRect(find.byIcon(Icons.chevron_right_rounded));
      if (dir == TextDirection.ltr) {
        expect(chevron.center.dx, greaterThan(card.center.dx));
      } else {
        expect(chevron.center.dx, lessThan(card.center.dx));
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('docked navigation bar: 80 dp tabs, pill behind the icon', (
    t,
  ) async {
    await t.pumpWidget(
      _app(
        Align(
          alignment: Alignment.bottomCenter,
          child: ChatTabBar(page: 1, selectedIndex: 1, onTap: (_) {}),
        ),
      ),
    );
    final pill = t.getRect(find.byKey(const ValueKey('shell-tab-indicator')));
    expect(pill.size, const Size(64, 32));
    final icon = t.getRect(find.byIcon(Icons.layers_rounded));
    expect(pill.center.dx, closeTo(icon.center.dx, 1));
    expect(pill.center.dy, closeTo(icon.center.dy, 1));
    expect(
      t.getSize(find.byType(ChatTabBar)).height,
      greaterThanOrEqualTo(NexusSize.navBar),
    );
  });
}
