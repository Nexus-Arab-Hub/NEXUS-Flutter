import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nexus/navigation/chat_route.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:nexus/widgets/nexus_ui/nexus_theme_controller.dart';
import 'package:nexus/widgets/chat_search_navigation.dart';

void main() {
  testWidgets('theme surfaces switch together on the first frame', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final theme = NexusThemeController.instance;
    await tester.pumpWidget(
      MaterialApp(
        home: NexusBackdrop(
          child: NexusThemeScope(
            builder: (context, p) =>
                ColoredBox(key: const ValueKey('surface'), color: p.ground),
          ),
        ),
      ),
    );
    await tester.pump();
    theme.value = false;
    await tester.pump();
    theme.value = true;
    await tester.pump();
    expect(
      tester.widget<ColoredBox>(find.byKey(const ValueKey('surface'))).color,
      NexusPalette.night.ground,
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      tester.widget<ColoredBox>(find.byKey(const ValueKey('surface'))).color,
      NexusPalette.night.ground,
    );
    await tester.pumpWidget(const SizedBox());
    theme.value = false;
  });

  testWidgets('chat routes finish in 250ms and support canceled back drags', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: const Scaffold(body: Text('Chats list')),
      ),
    );
    final route = ChatRoute<void>(
      builder: (_) => const Scaffold(body: Text('Conversation')),
    );
    nav.currentState!.push(route);
    await tester.pump();
    expect(route.transitionDuration, const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 251));
    expect(route.animation!.status, AnimationStatus.completed);
    final gesture = await tester.startGesture(const Offset(1, 250));
    await gesture.moveBy(const Offset(45, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-35, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Conversation'), findsOneWidget);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Chats list'), findsOneWidget);
  });

  testWidgets('search reaches both ends of a reversed variable-height list', (
    tester,
  ) async {
    final controller = ScrollController();
    final keys = List.generate(200, (_) => GlobalKey());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView.builder(
            controller: controller,
            reverse: true,
            itemCount: keys.length,
            itemBuilder: (_, i) => SizedBox(
              key: keys[i],
              height: 40.0 + i % 5 * 30,
              child: Text('message $i'),
            ),
          ),
        ),
      ),
    );
    for (final index in [190, 2]) {
      final operation = revealListItem(
        controller: controller,
        index: index,
        itemCount: keys.length,
        contextOf: (i) => keys[i].currentContext,
        duration: Duration.zero,
      );
      await tester.pumpAndSettle();
      expect(await operation, isTrue);
      final y = tester.getCenter(find.byKey(keys[index])).dy;
      expect(y, inInclusiveRange(0, 600));
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}
