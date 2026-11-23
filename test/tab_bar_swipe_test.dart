import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/screens/main_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

Finder _tab(String label) => find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == label,
    );

bool _selected(WidgetTester tester, String label) =>
    tester.widget<Semantics>(_tab(label)).properties.selected ?? false;

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpShell(WidgetTester tester) async {
    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2280);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MainLayout()));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shutdown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 5));
  }

  double indicatorX(WidgetTester tester) => tester
      .getCenter(find.byKey(const ValueKey('shell-tab-indicator')))
      .dx;

  testWidgets('while the finger moves, only the indicator follows: the tabs '
      'are not rebuilt every frame', (tester) async {
    await pumpShell(tester);

    var tabRebuilds = 0;
    var indicatorRebuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      // Ancestor walk only: nothing may query the tree mid-build.
      var inBar = false;
      element.visitAncestorElements((ancestor) {
        if (ancestor.widget is ChatTabBar) inBar = true;
        return !inBar;
      });
      if (!inBar) return;
      if (element.widget is InkWell) tabRebuilds++;
      if (element.widget is AnimatedBuilder) indicatorRebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    // A slow drag that stays short of halfway (no tab change).
    final gesture = await tester.startGesture(const Offset(300, 400));
    const frames = 12;
    for (var i = 0; i < frames; i++) {
      await gesture.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    await gesture.up();
    // A page shows a looping loading animation, so never "settled".
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(tabRebuilds, 0, reason: 'the tabs stay as built');
    expect(indicatorRebuilds, greaterThanOrEqualTo(frames - 1),
        reason: 'the indicator follows every frame');

    await shutdown(tester);
  });

  testWidgets('the indicator tracks the swipe and the selected tab follows '
      'the page', (tester) async {
    await pumpShell(tester);
    final tabWidth = tester.getSize(_tab('Home')).width;
    final start = indicatorX(tester);
    expect(_selected(tester, 'Home'), isTrue);

    // Drag a quarter of the screen: the indicator moves a quarter tab.
    final width = tester.getSize(find.byType(PageView)).width;
    final gesture = await tester.startGesture(Offset(width * .8, 400));
    await gesture.moveBy(Offset(-width / 4, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(-1, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(indicatorX(tester) - start, closeTo(tabWidth / 4, 2));

    // Past halfway: Workspaces becomes the selected tab before release.
    await gesture.moveBy(Offset(-width * .4, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_selected(tester, 'Workspaces'), isTrue);

    await gesture.up();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(indicatorX(tester) - start, closeTo(tabWidth, 1));
    expect(_selected(tester, 'Workspaces'), isTrue);

    await shutdown(tester);
  });

  testWidgets('tapping a tab still navigates, and the indicator lands on it',
      (tester) async {
    await pumpShell(tester);
    final tabWidth = tester.getSize(_tab('Home')).width;
    final start = indicatorX(tester);

    await tester.tap(find.text('Chats'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_selected(tester, 'Chats'), isTrue);
    expect(indicatorX(tester) - start, closeTo(2 * tabWidth, 1));
    final page = tester
        .widget<PageView>(find.byType(PageView))
        .controller!
        .page;
    expect(page, 2);

    await tester.tap(find.text('Home'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_selected(tester, 'Home'), isTrue);
    expect(indicatorX(tester), closeTo(start, 1));

    await shutdown(tester);
  });
}
